import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/mercado_pago_card_service.dart';

void main() {
  test('pays with a saved card without sending CPF from the app', () async {
    http.Request? capturedRequest;
    final service = MercadoPagoCardService(
      () => 'test-token',
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'card': {
              'id': 'card-1',
              'paymentMethodId': 'visa',
              'last4': '4242',
            },
          }),
          201,
        );
      }),
    );
    addTearDown(service.close);

    await service.payRide(
      serviceId: 'ride-1',
      cardId: 'card-1',
      cardToken: 'tokenized-card-token',
      paymentMethodId: 'visa',
      idempotencyKey: 'ride-1-attempt-1',
    );

    expect(
      capturedRequest?.url.path,
      endsWith('/payments/mercadopago-card/rides/ride-1/payment'),
    );
    expect(capturedRequest?.method, 'POST');
    expect(
      capturedRequest?.headers['Idempotency-Key'],
      'ride-1-attempt-1',
    );
    expect(jsonDecode(capturedRequest!.body), {
      'cardId': 'card-1',
      'cardToken': 'tokenized-card-token',
      'paymentMethodId': 'visa',
    });
  });

  test('preserves pending payment errors for safe status handling', () async {
    final service = MercadoPagoCardService(
      () => 'test-token',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'code': 'MERCADOPAGO_CARD_PAYMENT_PROCESSING',
            'error':
                'Já existe um pagamento desta corrida aguardando confirmação.',
          }),
          409,
        ),
      ),
    );
    addTearDown(service.close);

    await expectLater(
      service.payRide(
        serviceId: 'ride-1',
        cardId: 'card-1',
        cardToken: 'token-1',
        paymentMethodId: 'visa',
        idempotencyKey: 'ride-1-attempt-1',
      ),
      throwsA(
        isA<MercadoPagoCardApiException>()
            .having((error) => error.statusCode, 'statusCode', 409)
            .having(
              (error) => error.code,
              'code',
              'MERCADOPAGO_CARD_PAYMENT_PROCESSING',
            )
            .having(
              (error) => error.message,
              'message',
              'Já existe um pagamento desta corrida aguardando confirmação.',
            ),
      ),
    );
  });

  test(
    'requests a cash fallback after a definitive ride-card decline',
    () async {
      http.Request? capturedRequest;
      final service = MercadoPagoCardService(
        () => 'test-token',
        client: MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'serviceId': 'ride-1',
              'paymentMethod': 'CASH',
              'paymentStatus': 'PENDING',
            }),
            200,
          );
        }),
      );
      addTearDown(service.close);

      final result = await service.useCashAfterRideCardDecline('ride-1');

      expect(
        capturedRequest?.url.path,
        endsWith('/rides/ride-1/cash-fallback'),
      );
      expect(capturedRequest?.method, 'POST');
      expect(capturedRequest?.headers['Authorization'], 'Bearer test-token');
      expect(capturedRequest?.body, isEmpty);
      expect(result, {
        'serviceId': 'ride-1',
        'paymentMethod': 'CASH',
        'paymentStatus': 'PENDING',
      });
    },
  );

  test('preserves server errors that may follow payment processing', () async {
    final service = MercadoPagoCardService(
      () => 'test-token',
      client: MockClient(
        (_) async =>
            http.Response(jsonEncode({'error': 'Falha interna.'}), 500),
      ),
    );
    addTearDown(service.close);

    await expectLater(
      service.payRide(
        serviceId: 'ride-1',
        cardId: 'card-1',
        cardToken: 'token-1',
        paymentMethodId: 'visa',
        idempotencyKey: 'ride-1-attempt-1',
      ),
      throwsA(
        isA<MercadoPagoCardApiException>()
            .having((error) => error.statusCode, 'statusCode', 500)
            .having((error) => error.message, 'message', 'Falha interna.'),
      ),
    );
  });

  test(
    'preserves the HTTP status when the server response is not JSON',
    () async {
      final service = MercadoPagoCardService(
        () => 'test-token',
        client: MockClient(
          (_) async => http.Response('<html>error</html>', 502),
        ),
      );
      addTearDown(service.close);

      await expectLater(
        service.payRide(
          serviceId: 'ride-1',
          cardId: 'card-1',
          cardToken: 'token-1',
          paymentMethodId: 'visa',
          idempotencyKey: 'ride-1-attempt-1',
        ),
        throwsA(
          isA<MercadoPagoCardApiException>()
              .having((error) => error.statusCode, 'statusCode', 502)
              .having(
                (error) => error.message,
                'message',
                'O servidor não confirmou o resultado da operação.',
              ),
        ),
      );
    },
  );
}
