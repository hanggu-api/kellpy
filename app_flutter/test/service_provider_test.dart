import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/providers/service_provider.dart';

Map<String, dynamic> ride(String status) => {
  'id': 'ride-1',
  'clientId': 'client-1',
  'title': 'Viagem',
  'category': 'carro',
  'originLat': -7.1,
  'originLng': -48.2,
  'originAddress': 'Origem',
  'destLat': -7.2,
  'destLng': -48.3,
  'destAddress': 'Destino',
  'status': status,
  'createdAt': '2026-09-12T12:00:00Z',
  'updatedAt': '2026-09-12T12:00:00Z',
};

void main() {
  test(
    'atualiza corrida restaurada que ainda não está na lista local',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(req.url.path, endsWith('/ride-1/status'));
          return http.Response(jsonEncode(ride('CANCELLED')), 200);
        }),
      );
      addTearDown(provider.dispose);
      await provider.updateStatus('ride-1', 'CANCELLED');
      expect(provider.currentRequest?.status, 'CANCELLED');
      expect(provider.requests.single.id, 'ride-1');
      await provider.updateStatus('ride-1', 'CANCELLED');
      expect(provider.requests.length, 1);
    },
  );

  test(
    'envia a forma de pagamento e aceita resposta idempotente 200',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(jsonDecode(req.body)['paymentMethod'], 'PIX');
          expect(req.headers['idempotency-key'], 'ride:test-key');
          return http.Response(jsonEncode(ride('PENDING')), 200);
        }),
      );
      addTearDown(provider.dispose);
      final result = await provider.createService(
        title: 'Viagem',
        category: 'carro',
        originAddress: 'Origem',
        originLat: -7.1,
        originLng: -48.2,
        destAddress: 'Destino',
        destLat: -7.2,
        destLng: -48.3,
        paymentMethod: 'PIX',
        idempotencyKey: 'ride:test-key',
      );
      expect(result.id, 'ride-1');
      expect(provider.loading, isFalse);
    },
  );

  test('envia o token de crédito antes de criar a corrida', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(req.url.path, endsWith('/services'));
        expect(body['paymentMethod'], 'CARD');
        expect(body['cardToken'], 'temporary-card-token');
        expect(body['paymentMethodId'], 'visa');
        expect(body['paymentMethodType'], 'credit_card');
        expect(body['identificationNumber'], '12345678909');
        expect(body['installments'], 1);
        return http.Response(jsonEncode(ride('PENDING')), 201);
      }),
    );
    addTearDown(provider.dispose);

    await provider.createService(
      title: 'Viagem',
      category: 'carro',
      originAddress: 'Origem',
      originLat: -7.1,
      originLng: -48.2,
      destAddress: 'Destino',
      destLat: -7.2,
      destLng: -48.3,
      paymentMethod: 'CARD',
      cardToken: 'temporary-card-token',
      paymentMethodId: 'visa',
      paymentMethodType: 'credit_card',
      identificationNumber: '12345678909',
      idempotencyKey: 'ride:card-test',
    );
  });

  test(
    'preserva o id da corrida quando a pré-autorização do cartão falha',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'code': 'CARD_PREAUTHORIZATION_FAILED',
              'serviceId': 'failed-card-ride',
              'error': 'O cartão não autorizou o valor estimado.',
            }),
            402,
          );
        }),
      );
      addTearDown(provider.dispose);

      await expectLater(
        provider.createService(
          title: 'Viagem',
          category: 'carro',
          originAddress: 'Origem',
          originLat: -7.1,
          originLng: -48.2,
          destAddress: 'Destino',
          destLat: -7.2,
          destLng: -48.3,
          paymentMethod: 'CARD',
          cardToken: 'temporary-token',
          paymentMethodId: 'visa',
          paymentMethodType: 'credit_card',
        ),
        throwsA(
          isA<CardPreauthorizationFailure>()
              .having(
                (error) => error.serviceId,
                'serviceId',
                'failed-card-ride',
              )
              .having(
                (error) => error.message,
                'message',
                'O cartão não autorizou o valor estimado.',
              ),
        ),
      );
    },
  );

  test(
    'altera a forma de pagamento na mesma corrida e atualiza o estado local',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(req.method, 'POST');
          expect(req.url.path, endsWith('/services/ride-1/payment-method'));
          expect(req.headers.containsKey('authorization'), isTrue);
          expect(jsonDecode(req.body), {'method': 'PIX'});
          return http.Response(
            jsonEncode({
              ...ride('OFFERED'),
              'paymentMethod': 'PIX',
              'paymentStatus': 'PENDING',
            }),
            200,
          );
        }),
      );
      addTearDown(provider.dispose);

      final updated = await provider.changeRidePaymentMethod('ride-1', 'PIX');

      expect(updated.id, 'ride-1');
      expect(updated.paymentMethod, 'PIX');
      expect(provider.currentRequest?.paymentMethod, 'PIX');
      expect(provider.requests.single.paymentStatus, 'PENDING');
    },
  );

  test('consulta o orçamento de corrida no backend', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.url.path, endsWith('/services/quote'));
        expect(jsonDecode(req.body)['paymentMethod'], 'CARD');
        return http.Response(jsonEncode({'amount': 15.75}), 200);
      }),
    );
    addTearDown(provider.dispose);

    final quote = await provider.quoteService(
      category: 'carro',
      originLat: -7.1,
      originLng: -48.2,
      destLat: -7.2,
      destLng: -48.3,
      paymentMethod: 'CARD',
    );

    expect(quote['amount'], 15.75);
  });

  test('envia status sem motivo quando o cancelamento não tem razão', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['status'], 'CANCELLED');
        expect(body.containsKey('reason'), isFalse);
        return http.Response(jsonEncode(ride('CANCELLED')), 200);
      }),
    );
    addTearDown(provider.dispose);
    await provider.updateStatus('ride-1', 'CANCELLED');
    expect(provider.currentRequest?.status, 'CANCELLED');
  });

  test('avaliação sem comentário omite o campo opcional', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(jsonDecode(req.body), {'rating': 5});
        return http.Response('{}', 201);
      }),
    );
    addTearDown(provider.dispose);
    await provider.submitReview('ride-1', 5, null);
  });

  test('checkout omite campos opcionais nulos', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(jsonDecode(req.body), {});
        return http.Response(
          jsonEncode({
            'pix': {'qrCode': 'abc'},
          }),
          200,
        );
      }),
    );
    addTearDown(provider.dispose);
    final result = await provider.createPaymentCheckout('ride-1');
    expect(result['pix']['qrCode'], 'abc');
  });

  test('checkout expõe a resposta HTTP 402 do Mercado Pago', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'code': 'CARD_PAYMENT_NOT_PROCESSED',
            'error': 'O pagamento não foi processado.',
          }),
          402,
        );
      }),
    );
    addTearDown(provider.dispose);

    await expectLater(
      provider.createPaymentCheckout('ride-1'),
      throwsA(
        isA<Exception>().having(
          (error) => error.toString(),
          'message',
          contains('O pagamento não foi processado.'),
        ),
      ),
    );
  });

  test('carrega cartão salvo para o checkout de uma corrida', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.url.path, endsWith('/payments/checkout/ride-1/config'));
        expect(req.headers['authorization'], 'Bearer token');
        return http.Response(
          jsonEncode({
            'amount': 8.4,
            'cards': [
              {
                'id': 'mp-card-1',
                'brand': 'Mastercard',
                'last4': '3180',
                'paymentMethodId': 'master',
                'paymentMethodType': 'credit_card',
                'securityCodeLength': 3,
              },
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(provider.dispose);

    final config = await provider.getPaymentCheckoutConfig('ride-1');

    expect(config['cards'], [
      {
        'id': 'mp-card-1',
        'brand': 'Mastercard',
        'last4': '3180',
        'paymentMethodId': 'master',
        'paymentMethodType': 'credit_card',
        'securityCodeLength': 3,
      },
    ]);
  });

  test('checkout envia apenas o token e os metadados do cartão', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(jsonDecode(req.body), {
          'cardToken': 'temporary-token',
          'paymentMethodId': 'visa',
          'paymentMethodType': 'credit_card',
          'installments': 1,
          'identificationNumber': '12345678909',
        });
        expect(
          req.headers['idempotency-key'],
          'ride:ride-1:checkout:attempt-1',
        );
        expect(
          req.headers['x-request-id'],
          '123e4567-e89b-42d3-a456-426614174000',
        );
        return http.Response(jsonEncode({'paymentStatus': 'PAID'}), 200);
      }),
    );
    addTearDown(provider.dispose);

    final result = await provider.createPaymentCheckout(
      'ride-1',
      cardToken: 'temporary-token',
      paymentMethodId: 'visa',
      paymentMethodType: 'credit_card',
      identificationNumber: '12345678909',
      installments: 1,
      idempotencyKey: 'ride:ride-1:checkout:attempt-1',
      requestId: '123e4567-e89b-42d3-a456-426614174000',
    );

    expect(result['paymentStatus'], 'PAID');
  });

  test('remove cartão salvo pela API autenticada', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.method, 'DELETE');
        expect(req.url.path, endsWith('/payments/cards/card%2F1'));
        expect(req.headers['authorization'], 'Bearer token');
        return http.Response('', 204);
      }),
    );
    addTearDown(provider.dispose);

    await provider.deleteSavedPaymentCard('card/1');
  });

  test('envia o request ID ao salvar cartão tokenizado', () async {
    const requestId = '123e4567-e89b-42d3-a456-426614174000';
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.path, endsWith('/payments/cards'));
        expect(req.headers['x-request-id'], requestId);
        expect(jsonDecode(req.body), {'token': 'temporary-token'});
        return http.Response(
          jsonEncode({
            'card': {'id': 'card-1', 'brand': 'Visa', 'last4': '4242'},
          }),
          201,
        );
      }),
    );
    addTearDown(provider.dispose);

    final card = await provider.saveTokenizedPaymentCard(
      'temporary-token',
      requestId: requestId,
    );

    expect(card['id'], 'card-1');
  });

  test('consulta disponibilidade do Mercado Pago sandbox', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.method, 'GET');
        expect(
          req.url.path,
          endsWith('/payments/mercadopago/sandbox/availability'),
        );
        return http.Response(jsonEncode({'available': true}), 200);
      }),
    );
    addTearDown(provider.dispose);

    expect(await provider.getMercadoPagoSandboxAvailability(), isTrue);
  });

  test('salva cartão Mercado Pago na carteira do motorista da corrida', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.method, 'POST');
        expect(
          req.url.path,
          endsWith('/payments/mercadopago/sandbox/ride/ride-1/cards'),
        );
        expect(req.headers['idempotency-key'], 'save:ride-1:attempt-1');
        expect(jsonDecode(req.body), {
          'token': 'temporary-card-token',
          'paymentMethodId': 'visa',
        });
        return http.Response(jsonEncode({'card': {'id': 'seller-card-1'}}), 201);
      }),
    );
    addTearDown(provider.dispose);

    final result = await provider.saveMercadoPagoSandboxRideCard(
      'ride-1',
      token: 'temporary-card-token',
      paymentMethodId: 'visa',
      idempotencyKey: 'save:ride-1:attempt-1',
    );

    expect(result['card']['id'], 'seller-card-1');
  });

  test('cria pagamento Pix Mercado Pago para corrida concluída', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.method, 'POST');
        expect(
          req.url.path,
          endsWith('/payments/mercadopago/sandbox/ride/ride-1/payment'),
        );
        expect(req.headers['idempotency-key'], 'ride:ride-1:mp:pix');
        expect(jsonDecode(req.body), {'method': 'pix'});
        return http.Response(
          jsonEncode({'paymentStatus': 'PENDING', 'pix': {'qr_code': 'copy-me'}}),
          201,
        );
      }),
    );
    addTearDown(provider.dispose);

    final result = await provider.createMercadoPagoSandboxRidePayment(
      'ride-1',
      method: 'pix',
      idempotencyKey: 'ride:ride-1:mp:pix',
    );

    expect(result['paymentStatus'], 'PENDING');
    expect(result['pix']['qr_code'], 'copy-me');
  });

  test(
    'compartilha uma única requisição entre refreshes concorrentes',
    () async {
      final response = Completer<http.Response>();
      var requestCount = 0;
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((_) {
          requestCount++;
          return response.future;
        }),
      );
      addTearDown(provider.dispose);

      final first = provider.refreshService('ride-1');
      final second = provider.refreshService('ride-1');
      await Future<void>.delayed(Duration.zero);
      expect(identical(first, second), isTrue);
      expect(requestCount, 1);

      response.complete(http.Response(jsonEncode(ride('IN_PROGRESS')), 200));
      expect((await first)?.status, 'IN_PROGRESS');
      expect((await second)?.status, 'IN_PROGRESS');
    },
  );

  test('aborta refresh que excede o timeout configurado', () async {
    final aborted = Completer<void>();
    final provider = ServiceProvider(
      () => 'token',
      requestTimeout: const Duration(milliseconds: 20),
      client: MockClient.streaming((request, _) async {
        final abortable = request as http.AbortableRequest;
        abortable.abortTrigger!.then((_) => aborted.complete());
        await Completer<http.StreamedResponse>().future;
        throw StateError('Resposta não esperada');
      }),
    );
    addTearDown(provider.dispose);

    await expectLater(
      provider.refreshService('ride-1'),
      throwsA(isA<TimeoutException>()),
    );
    await aborted.future.timeout(const Duration(seconds: 1));
  });

  test(
    'ignora resposta de histórico iniciada antes da troca de usuário',
    () async {
      final response = Completer<http.Response>();
      var userId = 'client-1';
      final provider = ServiceProvider(
        () => 'token',
        userIdProvider: () => userId,
        client: MockClient((_) => response.future),
      );
      addTearDown(provider.dispose);

      final loading = provider.loadServices();
      await Future<void>.delayed(Duration.zero);
      userId = 'client-2';
      provider.synchronizeSession('client-2');
      response.complete(http.Response(jsonEncode([ride('COMPLETED')]), 200));
      await loading;

      expect(provider.requests, isEmpty);
      expect(provider.currentRequest, isNull);
    },
  );
}
