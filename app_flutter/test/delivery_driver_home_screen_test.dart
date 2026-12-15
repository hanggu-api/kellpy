import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/delivery_driver/delivery_driver_home_screen.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/osm_map.dart';
import 'package:flowai/widgets/swipe_to_confirm_button.dart';

void main() {
  testWidgets('submits delivery PIN and refreshes after closing its dialog', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(432, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic> delivery(String status) => {
      'assignmentId': 'assignment-delivery-pin',
      'orderId': 'order-delivery-pin',
      'status': status,
      'storeName': 'Restaurante de teste',
      'storeAddress': 'Rua da Loja, 10',
      'deliveryAddress': 'Rua do Cliente, 20',
      'storeLat': -5.526,
      'storeLng': -47.477,
      'destinationLat': -5.527,
      'destinationLng': -47.478,
      'items': [
        {'productName': 'Pedido de teste', 'quantity': 1},
      ],
    };

    var delivered = false;
    var deliveryFetchCount = 0;
    String? submittedPin;
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/v1/delivery-driver/invitations':
          return http.Response('[]', 200);
        case '/api/v1/delivery-driver/deliveries':
          deliveryFetchCount++;
          return http.Response(
            jsonEncode([delivery(delivered ? 'DELIVERED' : 'PICKED_UP')]),
            200,
          );
        case '/api/v1/delivery-driver/deliveries/'
            'assignment-delivery-pin/complete':
          submittedPin =
              (jsonDecode(request.body) as Map<String, dynamic>)['pin']
                  as String?;
          delivered = true;
          return http.Response(jsonEncode({'status': 'DELIVERED'}), 200);
        case '/api/v1/delivery-driver/availability':
          return http.Response(jsonEncode({'available': true}), 200);
        case '/api/v1/delivery-driver/profile':
          return http.Response(
            jsonEncode({
              'identityVerificationStatus': 'APPROVED',
              'vehicleVerificationStatus': 'APPROVED',
            }),
            200,
          );
        case '/api/v1/delivery-driver/earnings':
          return http.Response(
            jsonEncode({'confirmedCents': 0, 'confirmedDeliveries': 0}),
            200,
          );
        default:
          return http.Response('{}', 404);
      }
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: const MaterialApp(
            home: DeliveryDriverHomeScreen(showMapTiles: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Aumentar zoom'), findsOneWidget);
      await tester.tap(find.byTooltip('Aumentar zoom'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Voltar a acompanhar a entrega'), findsOneWidget);
      await tester.tap(find.byTooltip('Voltar a acompanhar a entrega'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Voltar a acompanhar a entrega'), findsNothing);

      await tester.drag(
        find.byKey(const Key('delivery-sheet-handle')),
        const Offset(0, -500),
      );
      await tester.pumpAndSettle();
      final confirmDelivery = find.text('Confirmar entrega');
      await tester.ensureVisible(confirmDelivery);
      await tester.tap(confirmDelivery);
      await tester.pumpAndSettle();

      final pinField = find.byType(TextField);
      expect(pinField, findsOneWidget);
      await tester.enterText(pinField, '123456');
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();

      expect(submittedPin, '123456');
      expect(delivered, isTrue);
      expect(deliveryFetchCount, greaterThan(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);

    client.close();
  });

  testWidgets(
    'requires confirmed Point payment before the driver can complete delivery',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(432, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var paymentStatus = 'UNPAID';
      var pointPaymentRequests = 0;
      var completeRequests = 0;
      Map<String, dynamic> pointDelivery() => {
        'assignmentId': 'assignment-point',
        'orderId': 'order-point',
        'status': 'PICKED_UP',
        'storeName': 'Restaurante Point',
        'storeAddress': 'Rua da Loja, 10',
        'deliveryAddress': 'Rua do Cliente, 20',
        'paymentMethod': 'CARD_ON_DELIVERY',
        'paymentStatus': paymentStatus,
        'totalCents': 6500,
        'items': [
          {'productName': 'Pedido Point', 'quantity': 1},
        ],
      };

      final client = MockClient((request) async {
        switch (request.url.path) {
          case '/api/v1/delivery-driver/invitations':
            return http.Response('[]', 200);
          case '/api/v1/delivery-driver/deliveries':
            return http.Response(jsonEncode([pointDelivery()]), 200);
          case '/api/v1/delivery-driver/deliveries/'
              'assignment-point/point-payment':
            pointPaymentRequests++;
            paymentStatus = pointPaymentRequests == 1 ? 'PENDING' : 'PAID';
            return http.Response(
              jsonEncode({
                'paymentStatus': paymentStatus,
                'amountCents': 6500,
                'applicationFeeCents': 50,
                'pointOrderId': 'point-order-1',
              }),
              200,
            );
          case '/api/v1/delivery-driver/deliveries/'
              'assignment-point/complete':
            completeRequests++;
            return http.Response(jsonEncode({'status': 'DELIVERED'}), 200);
          case '/api/v1/delivery-driver/availability':
            return http.Response(jsonEncode({'available': true}), 200);
          case '/api/v1/delivery-driver/profile':
            return http.Response(
              jsonEncode({
                'identityVerificationStatus': 'APPROVED',
                'vehicleVerificationStatus': 'APPROVED',
              }),
              200,
            );
          case '/api/v1/delivery-driver/earnings':
            return http.Response(
              jsonEncode({'confirmedCents': 0, 'confirmedDeliveries': 0}),
              200,
            );
          default:
            return http.Response('{}', 404);
        }
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          ChangeNotifierProvider(
            create: (_) => AuthProvider(),
            child: const MaterialApp(
              home: DeliveryDriverHomeScreen(showMapTiles: false),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.drag(
          find.byKey(const Key('delivery-sheet-handle')),
          const Offset(0, -500),
        );
        await tester.pumpAndSettle();

        final completeButton = find.widgetWithText(
          FilledButton,
          'Confirmar entrega',
        );
        await tester.ensureVisible(completeButton);
        expect(tester.widget<FilledButton>(completeButton).onPressed, isNull);
        expect(find.textContaining('65,00'), findsOneWidget);

        await tester.tap(find.text('Cobrar na maquininha'));
        await tester.pumpAndSettle();
        expect(find.text('Como o cliente vai pagar?'), findsOneWidget);
        await tester.tap(find.text('Pix'));
        await tester.pumpAndSettle();
        expect(pointPaymentRequests, 1);
        expect(find.text('Consultar maquininha'), findsOneWidget);
        expect(tester.widget<FilledButton>(completeButton).onPressed, isNull);

        await tester.tap(find.text('Consultar maquininha'));
        await tester.pumpAndSettle();
        expect(find.text('Como o cliente vai pagar?'), findsOneWidget);
        await tester.tap(find.text('Cartão de crédito'));
        await tester.pumpAndSettle();
        expect(pointPaymentRequests, 2);
        expect(find.text('Pagamento Point: confirmado'), findsOneWidget);
        expect(
          tester.widget<FilledButton>(completeButton).onPressed,
          isNotNull,
        );
        expect(completeRequests, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }, () => client);

      client.close();
    },
  );

  testWidgets(
    'matches the driver map layout and shows linked-store status and invite cards',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(432, 960);
      tester.view.devicePixelRatio = 1;
      final client = MockClient((request) async {
        switch (request.url.path) {
          case '/api/v1/delivery-driver/invitations':
            return http.Response(
              jsonEncode([
                {
                  'id': 'pending-1',
                  'status': 'PENDING',
                  'storeId': 'store-pending',
                  'storeName': 'Novo Restaurante',
                  'storeType': 'food',
                  'address': 'Rua Nova, 10',
                  'city': 'Imperatriz',
                },
                {
                  'id': 'accepted-open',
                  'status': 'ACCEPTED',
                  'storeId': 'store-open',
                  'storeName': 'Loja Aberta',
                  'storeType': 'food',
                  'lat': -5.526,
                  'lng': -47.477,
                  'openNow': 1,
                  'openingHours': 'Seg-Sex: 8h-18h',
                },
                {
                  'id': 'accepted-closed',
                  'status': 'ACCEPTED',
                  'storeId': 'store-closed',
                  'storeName': 'Loja Fechada',
                  'storeType': 'pharmacy',
                  'lat': -5.527,
                  'lng': -47.478,
                  'openNow': 0,
                  'openingHours': 'Seg-Sex: 8h-18h',
                },
              ]),
              200,
            );
          case '/api/v1/delivery-driver/deliveries':
            return http.Response('[]', 200);
          case '/api/v1/delivery-driver/availability':
            return http.Response(jsonEncode({'available': true}), 200);
          case '/api/v1/delivery-driver/profile':
            return http.Response(
              jsonEncode({
                'identityVerificationStatus': 'APPROVED',
                'vehicleVerificationStatus': 'APPROVED',
              }),
              200,
            );
          case '/api/v1/delivery-driver/earnings':
            return http.Response(
              jsonEncode({'confirmedCents': 1250, 'confirmedDeliveries': 1}),
              200,
            );
          default:
            return http.Response('{}', 404);
        }
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          ChangeNotifierProvider(
            create: (_) => AuthProvider(),
            child: const MaterialApp(
              home: DeliveryDriverHomeScreen(showMapTiles: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppBar), findsNothing);
        expect(find.text('Novo Restaurante'), findsOneWidget);
        expect(find.byType(DraggableScrollableSheet), findsOneWidget);
        expect(find.text('Loja Aberta'), findsNothing);
        expect(find.text('Loja Fechada'), findsNothing);
        expect(
          find.text('Nenhuma entrega disponível no momento.'),
          findsNothing,
        );

        final island = tester.widget<AnimatedContainer>(
          find.byKey(const Key('delivery-driver-earnings-island')),
        );
        expect(
          (island.decoration! as BoxDecoration).color,
          DriverColors.primary,
        );
        expect(find.text('12,50'), findsOneWidget);

        final map = tester.widget<OsmMap>(find.byType(OsmMap));
        expect(map.initialZoom, homeMapZoom);
        expect(map.pitch, standardMapPitch);
        expect(
          find.byKey(const Key('delivery-store-marker-store-open')),
          findsOneWidget,
        );
        final closedMarkerOpacity = tester.widget<Opacity>(
          find.descendant(
            of: find.byKey(const Key('delivery-store-marker-store-closed')),
            matching: find.byType(Opacity),
          ),
        );
        expect(closedMarkerOpacity.opacity, 0.5);

        await tester.tap(
          find.byKey(const Key('delivery-store-marker-store-closed')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Loja Fechada'), findsOneWidget);
        expect(find.text('Farmácia • Fechada agora'), findsOneWidget);
        expect(find.text('Horário: Seg-Sex: 8h-18h'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }, () => client);

      client.close();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );

  testWidgets('hides the invitation panel when there are no new invites', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(432, 960);
    tester.view.devicePixelRatio = 1;
    var invitationRequests = 0;
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/v1/delivery-driver/invitations':
          invitationRequests++;
          if (invitationRequests > 1) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'new-pending',
                  'status': 'PENDING',
                  'storeId': 'new-store',
                  'storeName': 'Convite recebido',
                },
              ]),
              200,
            );
          }
          return http.Response('[]', 200);
        case '/api/v1/delivery-driver/deliveries':
          return http.Response('[]', 200);
        case '/api/v1/delivery-driver/availability':
          return http.Response(jsonEncode({'available': true}), 200);
        case '/api/v1/delivery-driver/profile':
          return http.Response(
            jsonEncode({
              'identityVerificationStatus': 'APPROVED',
              'vehicleVerificationStatus': 'APPROVED',
            }),
            200,
          );
        case '/api/v1/delivery-driver/earnings':
          return http.Response(
            jsonEncode({'confirmedCents': 0, 'confirmedDeliveries': 0}),
            200,
          );
        default:
          return http.Response('{}', 404);
      }
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: const MaterialApp(
            home: DeliveryDriverHomeScreen(showMapTiles: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DraggableScrollableSheet), findsNothing);
      expect(find.text('Novos convites'), findsNothing);
      expect(find.text('Você não tem novos convites de lojas.'), findsNothing);
      expect(find.byType(OsmMap), findsOneWidget);
      expect(find.text('Convite recebido'), findsNothing);

      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();

      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      expect(find.text('Convite recebido'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);

    client.close();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('shows the driver-style offer overlay and accepts by swiping', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(432, 960);
    tester.view.devicePixelRatio = 1;
    var offerResponseSent = false;
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/v1/delivery-driver/invitations':
          return http.Response('[]', 200);
        case '/api/v1/delivery-driver/deliveries':
          return http.Response(
            offerResponseSent
                ? '[]'
                : jsonEncode([
                    {
                      'assignmentId': 'assignment-1',
                      'status': 'OFFERED',
                      'storeName': 'Restaurante Central',
                      'storeAddress': 'Rua das Flores, 20',
                      'courierFeeCents': 1250,
                      'deliveryDistanceMeters': 5400,
                      'items': [
                        {
                          'productName': 'Pizza de frango',
                          'quantity': 2,
                          'variantName': 'Grande',
                          'notes': 'Sem cebola',
                        },
                      ],
                    },
                  ]),
            200,
          );
        case '/api/v1/delivery-driver/deliveries/assignment-1/accept':
          expect(request.method, 'POST');
          offerResponseSent = true;
          return http.Response(jsonEncode({'status': 'ASSIGNED'}), 200);
        case '/api/v1/delivery-driver/availability':
          return http.Response(jsonEncode({'available': true}), 200);
        case '/api/v1/delivery-driver/profile':
          return http.Response(
            jsonEncode({
              'identityVerificationStatus': 'APPROVED',
              'vehicleVerificationStatus': 'APPROVED',
            }),
            200,
          );
        case '/api/v1/delivery-driver/earnings':
          return http.Response(
            jsonEncode({'confirmedCents': 0, 'confirmedDeliveries': 0}),
            200,
          );
        default:
          return http.Response('{}', 404);
      }
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
          child: const MaterialApp(
            home: DeliveryDriverHomeScreen(showMapTiles: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(OsmMap), findsNWidgets(2));
      expect(find.text('Nova entrega disponível'), findsOneWidget);
      expect(find.text('Restaurante Central'), findsOneWidget);
      expect(find.text('Rua das Flores, 20'), findsOneWidget);
      expect(find.textContaining('12,50'), findsOneWidget);
      expect(find.text('Distância: 5.4 km'), findsOneWidget);
      expect(find.text('2 × Pizza de frango'), findsOneWidget);
      expect(find.text('Opção: Grande'), findsOneWidget);
      expect(find.text('Observação: Sem cebola'), findsOneWidget);
      expect(
        find.byKey(const Key('delivery-offer-accept-swipe')),
        findsOneWidget,
      );
      expect(find.byType(SwipeToConfirmButton), findsOneWidget);
      expect(tester.takeException(), isNull);

      final swipe = find.byKey(const Key('delivery-offer-accept-swipe'));
      await tester.dragFrom(
        tester.getTopLeft(swipe) + const Offset(20, 32),
        const Offset(500, 0),
      );
      await tester.pumpAndSettle();

      expect(offerResponseSent, isTrue);
      expect(find.text('Nova entrega disponível'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);

    client.close();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
