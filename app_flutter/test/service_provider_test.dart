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

  test('carrega os cartões salvos da conta Stripe do passageiro', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.method, 'GET');
        expect(req.url.path, endsWith('/payments/cards'));
        expect(req.headers['authorization'], 'Bearer token');
        return http.Response(
          jsonEncode({
            'cards': [
              {
                'id': 'pm_card_1',
                'brand': 'visa',
                'last4': '4242',
                'isDefault': true,
              },
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(provider.dispose);

    final cards = await provider.getSavedCards();

    expect(cards.single['id'], 'pm_card_1');
    expect(cards.single['isDefault'], isTrue);
  });

  test('gerencia cartões tokenizados Mercado Pago na carteira', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.headers['authorization'], 'Bearer token');
        if (req.url.path.endsWith('/cards/config')) {
          expect(req.method, 'GET');
          expect(req.headers['x-request-id'], isNotEmpty);
          return http.Response(
            jsonEncode({
              'enabled': true,
              'publicKey': 'TEST-public-key',
              'sandboxMode': true,
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/cards')) {
          if (req.method == 'GET') {
            expect(req.headers['x-request-id'], isNotEmpty);
            return http.Response(
              jsonEncode({
                'cards': [
                  {'id': 'mp-card-1', 'brand': 'Visa', 'last4': '4242'},
                ],
              }),
              200,
            );
          }
          expect(req.headers['x-request-id'], 'wallet-save-reference');
          expect(jsonDecode(req.body), {'token': 'mp-token', 'consent': true});
          return http.Response(
            jsonEncode({
              'card': {'id': 'mp-card-1', 'brand': 'Visa', 'last4': '4242'},
            }),
            201,
          );
        }
        expect(req.method, 'DELETE');
        expect(req.url.path, endsWith('/cards/mp-card-1'));
        expect(req.headers['x-request-id'], isNotEmpty);
        return http.Response('', 204);
      }),
    );
    addTearDown(provider.dispose);

    final config = await provider.getMercadoPagoSavedCardConfig();
    final cards = await provider.getMercadoPagoSavedCards();
    final saved = await provider.saveMercadoPagoCard(
      tokenizedCard: 'mp-token',
      consent: true,
      diagnosticRequestId: 'wallet-save-reference',
    );
    await provider.removeMercadoPagoCard('mp-card-1');

    expect(config['publicKey'], 'TEST-public-key');
    expect(cards.single['last4'], '4242');
    expect(saved['id'], 'mp-card-1');
  });

  test(
    'cria SetupIntent Stripe somente após consentimento explícito',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(req.method, 'POST');
          expect(req.url.path, endsWith('/payments/cards/setup-intent'));
          expect(req.headers['authorization'], 'Bearer token');
          expect(req.headers['idempotency-key'], startsWith('card-setup:'));
          expect(jsonDecode(req.body), {'consent': true});
          return http.Response(
            jsonEncode({'setupIntentClientSecret': 'seti_secret'}),
            200,
          );
        }),
      );
      addTearDown(provider.dispose);

      expect(
        await provider.createStripeSetupIntent(consent: true),
        'seti_secret',
      );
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

  test('paga e confirma Pix antes de solicitar a corrida', () async {
    var rideCreated = false;
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        if (req.url.path.endsWith('/pix-prepayments')) {
          expect(req.method, 'POST');
          expect(req.headers['idempotency-key'], 'ride:pix-prepayment');
          expect(jsonDecode(req.body), {
            'category': 'carro',
            'originAddress': 'Origem',
            'originLat': -7.1,
            'originLng': -48.2,
            'destAddress': 'Destino',
            'destLat': -7.2,
            'destLng': -48.3,
          });
          return http.Response(
            jsonEncode({
              'prepaymentId': 'pix-prepayment-1',
              'status': 'PENDING',
              'amount': 0.5,
              'qrCode': 'pix-copia-cola',
            }),
            201,
          );
        }
        if (req.url.path.endsWith('/pix-prepayments/pix-prepayment-1/status')) {
          expect(req.method, 'GET');
          return http.Response(
            jsonEncode({'status': 'PAID', 'serviceRequestId': null}),
            200,
          );
        }
        if (req.url.path.endsWith('/services')) {
          rideCreated = true;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['paymentMethod'], 'PIX');
          expect(body['pixPrepaymentId'], 'pix-prepayment-1');
          expect(req.headers['idempotency-key'], 'ride:pix-create');
          return http.Response(jsonEncode(ride('PENDING')), 201);
        }
        throw StateError('Rota inesperada: ${req.url}');
      }),
    );
    addTearDown(provider.dispose);

    final prepayment = await provider.createMercadoPagoPixPrepayment(
      category: 'carro',
      originAddress: 'Origem',
      originLat: -7.1,
      originLng: -48.2,
      destAddress: 'Destino',
      destLat: -7.2,
      destLng: -48.3,
      idempotencyKey: 'ride:pix-prepayment',
    );
    expect(prepayment['status'], 'PENDING');
    expect(rideCreated, isFalse);

    final status = await provider.refreshMercadoPagoPixPrepaymentStatus(
      'pix-prepayment-1',
    );
    expect(status['status'], 'PAID');
    expect(rideCreated, isFalse);

    await provider.createService(
      title: 'Viagem',
      category: 'carro',
      originAddress: 'Origem',
      originLat: -7.1,
      originLng: -48.2,
      destAddress: 'Destino',
      destLat: -7.2,
      destLng: -48.3,
      paymentMethod: 'PIX',
      pixPrepaymentId: prepayment['prepaymentId'] as String,
      idempotencyKey: 'ride:pix-create',
    );
    expect(rideCreated, isTrue);
  });

  test('cria corrida com Stripe sem enviar dados do cartão', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(req.url.path, endsWith('/services'));
        expect(body['paymentMethod'], 'CARD');
        expect(body.keys, containsAll(['paymentMethod']));
        expect(body.keys, isNot(contains('cardToken')));
        expect(body.keys, isNot(contains('identificationNumber')));
        return http.Response(
          jsonEncode({
            ...ride('PAYMENT_AUTHORIZING'),
            'paymentIntentClientSecret': 'pi_secret_test',
          }),
          201,
        );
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
      idempotencyKey: 'ride:card-test',
    );
    expect(
      provider.currentRequest?.paymentIntentClientSecret,
      'pi_secret_test',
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

  test(
    'permite alternar entre os métodos online do PagBank na corrida',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(req.method, 'POST');
          expect(req.url.path, endsWith('/services/ride-1/payment-method'));
          expect(jsonDecode(req.body), {'method': 'PAGBANK_CARD'});
          return http.Response(
            jsonEncode({
              ...ride('COMPLETED'),
              'paymentMethod': 'PAGBANK_CARD',
              'paymentStatus': 'PENDING',
            }),
            200,
          );
        }),
      );
      addTearDown(provider.dispose);

      final updated = await provider.changeRidePaymentMethod(
        'ride-1',
        'PAGBANK_CARD',
      );

      expect(updated.paymentMethod, 'PAGBANK_CARD');
    },
  );

  test(
    'inicia pagamento PagBank com idempotência e token do cartão salvo',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(req.method, 'POST');
          expect(
            req.url.path,
            endsWith('/payments/pagbank/rides/ride-1/payments'),
          );
          expect(req.headers['idempotency-key'], isNotEmpty);
          expect(jsonDecode(req.body), {
            'method': 'CARD',
            'savedCardId': 'saved-card-1',
            'securityCode': '123',
          });
          return http.Response(
            jsonEncode({
              'paymentStatus': 'PENDING',
              'orderId': 'ORDE_12345678',
            }),
            201,
          );
        }),
      );
      addTearDown(provider.dispose);

      final payment = await provider.payRideWithPagBank(
        serviceId: 'ride-1',
        method: 'CARD',
        savedCardId: 'saved-card-1',
        securityCode: '123',
      );

      expect(payment['paymentStatus'], 'PENDING');
    },
  );

  test('aceita dinheiro como alternativa após recusa do cartão', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.path, endsWith('/services/ride-1/payment-method'));
        expect(jsonDecode(req.body), {'method': 'CASH'});
        return http.Response(
          jsonEncode({
            ...ride('PENDING'),
            'paymentMethod': 'CASH',
            'paymentStatus': 'PENDING',
          }),
          200,
        );
      }),
    );
    addTearDown(provider.dispose);

    final updated = await provider.changeRidePaymentMethod('ride-1', 'CASH');

    expect(updated.paymentMethod, 'CASH');
    expect(provider.currentRequest?.paymentMethod, 'CASH');
  });

  test('aceita cartão na maquininha como forma de pagamento', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(jsonDecode(req.body), {'method': 'CARD'});
        return http.Response(
          jsonEncode({
            ...ride('ARRIVED'),
            'paymentMethod': 'CARD',
            'paymentStatus': 'PENDING',
          }),
          200,
        );
      }),
    );
    addTearDown(provider.dispose);

    final updated = await provider.changeRidePaymentMethod('ride-1', 'CARD');

    expect(updated.paymentMethod, 'CARD');
  });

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

  test('checkout expõe a resposta HTTP 402 do Stripe', () async {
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

  test('carrega apenas a chave publicável Stripe para o cliente', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.url.path, endsWith('/payments/public-config'));
        expect(req.headers['authorization'], 'Bearer token');
        return http.Response(
          jsonEncode({
            'provider': 'stripe',
            'publishableKey': 'pk_test_public',
          }),
          200,
        );
      }),
    );
    addTearDown(provider.dispose);

    expect(await provider.getStripePublishableKey(), 'pk_test_public');
  });

  test(
    'checkout envia apenas a chave de idempotência, sem dados de cartão',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(jsonDecode(req.body), {});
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
        idempotencyKey: 'ride:ride-1:checkout:attempt-1',
        requestId: '123e4567-e89b-42d3-a456-426614174000',
      );

      expect(result['paymentStatus'], 'PAID');
    },
  );

  test(
    '404 da corrida limpa dados antigos e retorna erro definitivo',
    () async {
      var refreshCount = 0;
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((_) async {
          refreshCount++;
          if (refreshCount == 1) {
            return http.Response(jsonEncode(ride('IN_PROGRESS')), 200);
          }
          return http.Response(
            jsonEncode({'error': 'Solicitação não encontrada'}),
            404,
          );
        }),
      );
      addTearDown(provider.dispose);

      await provider.refreshService('ride-1');
      expect(provider.requests, hasLength(1));
      expect(provider.currentRequest?.id, 'ride-1');

      await expectLater(
        provider.refreshService('ride-1'),
        throwsA(isA<ServiceNotFoundException>()),
      );
      expect(provider.requests, isEmpty);
      expect(provider.currentRequest, isNull);
    },
  );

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
