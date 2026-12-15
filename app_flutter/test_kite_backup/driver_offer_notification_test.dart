import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/driver_offer_notification.dart';

void main() {
  group('DriverOfferNotificationData', () {
    test(
      'formats fare, pickup distance, trip distance, and route addresses',
      () {
        final offer = DriverOfferNotificationData.tryParse({
          'type': 'DISPATCH',
          'serviceId': 'ride-1',
          'offerId': 'offer-1',
          'title': 'Nova corrida para você',
          'amount': '20.00',
          'distanceToPickupKm': '1.1',
          'distanceTotalKm': '3.4',
          'originAddress': 'Rua de Origem, 10',
          'destination': 'Avenida de Destino, 20',
        });

        expect(offer, isNotNull);
        expect(offer!.title, 'Nova corrida para você');
        expect(offer.amountLabel, contains('20,00'));
        expect(offer.body, contains('Até embarque: 1,1 km'));
        expect(offer.body, contains('Viagem: 3,4 km'));
        expect(offer.body, contains('Rua de Origem, 10'));
        expect(offer.body, contains('Avenida de Destino, 20'));
        expect(offer.payload, contains('offerId'));
      },
    );

    test('ignores malformed or unrelated push data', () {
      expect(
        DriverOfferNotificationData.tryParse({
          'type': 'SYSTEM_ANNOUNCEMENT',
          'serviceId': 'ride-1',
          'offerId': 'offer-1',
        }),
        isNull,
      );
      expect(
        DriverOfferNotificationData.tryParse({
          'type': 'DISPATCH',
          'serviceId': 'ride-1',
        }),
        isNull,
      );
    });
  });

  group('respondToDriverOffer', () {
    test(
      'posts an authenticated acceptance to the existing endpoint',
      () async {
        http.Request? sentRequest;
        final client = MockClient((request) async {
          sentRequest = request;
          return http.Response('{}', 200);
        });

        await respondToDriverOffer(
          offerId: 'offer-1',
          actionId: DriverOfferAction.accept,
          token: 'session-token',
          client: client,
        );

        expect(sentRequest!.method, 'POST');
        expect(
          sentRequest!.url.path,
          endsWith('/services/offers/offer-1/accept-provider'),
        );
        expect(sentRequest!.headers['Authorization'], 'Bearer session-token');
      },
    );

    test('posts an authenticated rejection to the existing endpoint', () async {
      http.Request? sentRequest;
      final client = MockClient((request) async {
        sentRequest = request;
        return http.Response('{}', 200);
      });

      await respondToDriverOffer(
        offerId: 'offer-1',
        actionId: DriverOfferAction.decline,
        token: 'session-token',
        client: client,
      );

      expect(sentRequest!.method, 'POST');
      expect(
        sentRequest!.url.path,
        endsWith('/services/offers/offer-1/decline'),
      );
      expect(sentRequest!.headers['Authorization'], 'Bearer session-token');
    });

    test(
      'surfaces an expired-offer response instead of reporting success',
      () async {
        final client = MockClient(
          (_) async =>
              http.Response(jsonEncode({'error': 'Oferta expirada'}), 409),
        );

        await expectLater(
          respondToDriverOffer(
            offerId: 'offer-1',
            actionId: DriverOfferAction.accept,
            token: 'session-token',
            client: client,
          ),
          throwsA(isA<DriverOfferActionException>()),
        );
      },
    );
  });
}
