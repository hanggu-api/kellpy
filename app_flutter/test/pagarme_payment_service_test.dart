import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/pagarme_payment_service.dart';

void main() {
  test('tokenizes cards using the Pagar.me public-key token endpoint', () async {
    http.Request? capturedRequest;
    final service = PagarmePaymentService(
      () => null,
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(jsonEncode({'id': 'tok_test_card'}), 200);
      }),
    );
    addTearDown(service.close);

    await service.tokenizeCard(
      publicKey: 'pk_test_public',
      number: '4000000000000010',
      holderName: 'Passageiro de teste',
      expirationMonth: 12,
      expirationYear: 2030,
      securityCode: '123',
    );

    expect(capturedRequest?.url.host, 'api.pagar.me');
    expect(capturedRequest?.url.path, '/core/v5/tokens');
    expect(capturedRequest?.url.queryParameters['appId'], 'pk_test_public');
  });

  test(
    'sends the signed-in passenger token when checking saved cards',
    () async {
      final service = PagarmePaymentService(
        () => 'passenger-token',
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer passenger-token');
          expect(request.method, 'GET');
          expect(request.url.path, endsWith('/payments/pagarme/cards'));
          return http.Response(jsonEncode({'cards': []}), 200);
        }),
      );
      addTearDown(service.close);

      expect(await service.getCard(), {'cards': []});
    },
  );
}
