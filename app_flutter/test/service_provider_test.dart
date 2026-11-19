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
  test('loads Mercado Pago online card from ride payment methods', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.url.path, endsWith('/services/pricing-config'));
        return http.Response(
          jsonEncode({
            'availablePaymentMethods': ['MERCADOPAGO_CARD', 'CASH'],
          }),
          200,
        );
      }),
    );
    addTearDown(provider.dispose);

    final config = await provider.getRidePricingConfig();

    expect(config['availablePaymentMethods'], ['MERCADOPAGO_CARD', 'CASH']);
  });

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
    'solicita uma nova tentativa de despacho e atualiza a corrida',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          if (req.method == 'POST') {
            expect(req.url.path, endsWith('/ride-1/redispatch'));
            expect(jsonDecode(req.body), isEmpty);
            return http.Response(
              jsonEncode({
                'serviceId': 'ride-1',
                'status': 'PENDING',
                'dispatchQueued': true,
              }),
              202,
            );
          }
          expect(req.method, 'GET');
          expect(req.url.path, endsWith('/ride-1'));
          return http.Response(jsonEncode(ride('PENDING')), 200);
        }),
      );
      addTearDown(provider.dispose);

      expect(await provider.retryRideDispatch('ride-1'), isTrue);

      expect(provider.currentRequest?.id, 'ride-1');
      expect(provider.currentRequest?.status, 'PENDING');
    },
  );

  test(
    'aceita nova solicitação enquanto outra busca já está em andamento',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          if (req.method == 'POST') {
            return http.Response(
              jsonEncode({
                'serviceId': 'ride-1',
                'status': 'PENDING',
                'dispatchQueued': false,
                'alreadyQueued': true,
              }),
              202,
            );
          }
          return http.Response(jsonEncode(ride('PENDING')), 200);
        }),
      );
      addTearDown(provider.dispose);

      expect(await provider.retryRideDispatch('ride-1'), isFalse);
      expect(provider.currentRequest?.status, 'PENDING');
    },
  );

  test(
    'continua propagando erros quando a corrida não pode ser redistribuída',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'error': 'Esta corrida não está disponível para nova busca',
            }),
            409,
          ),
        ),
      );
      addTearDown(provider.dispose);

      await expectLater(
        provider.retryRideDispatch('ride-1'),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains('não está disponível'),
          ),
        ),
      );
    },
  );

  test('aplica localização do motorista e ignora amostras antigas', () async {
    final body = ride('ACCEPTED')
      ..['assignedDriver'] = {
        'id': 'provider-1',
        'name': 'Motorista',
        'vehicleType': 'carro',
        'lat': -7.1,
        'lng': -48.2,
        'heading': 90,
        'locationUpdatedAt': '2026-09-12T12:00:00Z',
      };
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((_) async => http.Response(jsonEncode(body), 200)),
    );
    addTearDown(provider.dispose);

    await provider.refreshService('ride-1');
    provider.updateDriverLocationLocally(
      'ride-1',
      -7.11,
      -48.21,
      heading: 180,
      locationUpdatedAt: DateTime.parse('2026-09-12T12:00:05Z'),
    );
    provider.updateDriverLocationLocally(
      'ride-1',
      -7.12,
      -48.22,
      locationUpdatedAt: DateTime.parse('2026-09-12T12:00:03Z'),
    );

    expect(provider.currentRequest?.assignedDriver?.lat, -7.11);
    expect(provider.currentRequest?.assignedDriver?.lng, -48.21);
    expect(provider.currentRequest?.assignedDriver?.heading, 180);
  });

  test('aplica aceite recebido pelo WebSocket antes do refresh HTTP', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient(
        (_) async => http.Response(jsonEncode(ride('OFFERED')), 200),
      ),
    );
    addTearDown(provider.dispose);

    await provider.refreshService('ride-1');
    provider.updateRideStatusLocally('ride-1', 'ACCEPTED');

    expect(provider.currentRequest?.status, 'ACCEPTED');
    expect(provider.requests.single.status, 'ACCEPTED');
  });

  test(
    'refresh atrasado não substitui posição recebida em tempo real',
    () async {
      final staleResponse = Completer<http.Response>();
      var requestCount = 0;
      Map<String, dynamic> rideWithDriver(String updatedAt, double lat) =>
          ride('ACCEPTED')
            ..['assignedDriver'] = {
              'id': 'provider-1',
              'name': 'Motorista',
              'vehicleType': 'carro',
              'lat': lat,
              'lng': -48.2,
              'locationUpdatedAt': updatedAt,
            };
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((_) async {
          requestCount++;
          if (requestCount == 1) {
            return http.Response(
              jsonEncode(rideWithDriver('2026-09-12T12:00:01Z', -7.1)),
              200,
            );
          }
          return staleResponse.future;
        }),
      );
      addTearDown(provider.dispose);

      await provider.refreshService('ride-1');
      final refresh = provider.refreshService('ride-1');
      await Future<void>.delayed(Duration.zero);
      provider.updateDriverLocationLocally(
        'ride-1',
        -7.13,
        -48.23,
        locationUpdatedAt: DateTime.parse('2026-09-12T12:00:03Z'),
      );
      staleResponse.complete(
        http.Response(
          jsonEncode(rideWithDriver('2026-09-12T12:00:02Z', -7.12)),
          200,
        ),
      );
      await refresh;

      expect(provider.currentRequest?.assignedDriver?.lat, -7.13);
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

  test('consulta autorização para cobranças automáticas Stripe', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.method, 'GET');
        expect(req.url.path, endsWith('/payments/cards/off-session-consent'));
        return http.Response(jsonEncode({'enabled': false}), 200);
      }),
    );
    addTearDown(provider.dispose);
    expect(await provider.getStripeOffSessionConsent(), isFalse);
  });

  test('salva a decisão de autorização de cobranças automáticas', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.path, endsWith('/payments/cards/off-session-consent'));
        expect(jsonDecode(req.body), {'enabled': true});
        return http.Response(jsonEncode({'enabled': true}), 200);
      }),
    );
    addTearDown(provider.dispose);
    await provider.setStripeOffSessionConsent(enabled: true);
  });

  test(
    'cria SetupIntent Stripe usando a autorização salva no servidor',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(req.method, 'POST');
          expect(req.url.path, endsWith('/payments/cards/setup-intent'));
          expect(req.headers['authorization'], 'Bearer token');
          expect(req.headers['idempotency-key'], startsWith('card-setup:'));
          expect(jsonDecode(req.body), {});
          return http.Response(
            jsonEncode({'setupIntentClientSecret': 'seti_secret'}),
            200,
          );
        }),
      );
      addTearDown(provider.dispose);

      expect(await provider.createStripeSetupIntent(), 'seti_secret');
    },
  );

  test(
    'envia a forma de pagamento e aceita resposta idempotente 200',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['paymentMethod'], 'CASH');
          expect(body['fareQuoteToken'], 'signed-fare-quote');
          expect(body.containsKey('scheduledFor'), isFalse);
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
        paymentMethod: 'CASH',
        fareQuoteToken: 'signed-fare-quote',
        idempotencyKey: 'ride:test-key',
      );
      expect(result.id, 'ride-1');
      expect(provider.loading, isFalse);
    },
  );

  test(
    'envia CARD na solicitação e lê o segredo de confirmação da Stripe',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(jsonDecode(req.body)['paymentMethod'], 'CARD');
          expect(jsonDecode(req.body)['fareQuoteToken'], 'signed-fare-quote');
          return http.Response(
            jsonEncode({
              ...ride('PAYMENT_AUTHORIZING'),
              'paymentMethod': 'CARD',
              'paymentGateway': 'STRIPE',
              'paymentIntentClientSecret': 'pi_secret',
            }),
            201,
          );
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
        paymentMethod: 'CARD',
        fareQuoteToken: 'signed-fare-quote',
        idempotencyKey: 'ride:card-test',
      );

      expect(result.status, 'PAYMENT_AUTHORIZING');
      expect(result.paymentMethod, 'CARD');
      expect(result.paymentIntentClientSecret, 'pi_secret');
    },
  );

  test('envia o tipo de pagamento escolhido na maquininha Point', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['paymentMethod'], 'MERCADOPAGO_POINT');
        expect(body['pointTender'], 'DEBIT');
        return http.Response(
          jsonEncode({
            ...ride('PENDING'),
            'paymentMethod': 'MERCADOPAGO_POINT',
            'pointTender': 'DEBIT',
          }),
          201,
        );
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
      paymentMethod: 'MERCADOPAGO_POINT',
      pointTender: 'DEBIT',
      fareQuoteToken: 'signed-fare-quote',
      idempotencyKey: 'ride:point-tender-test',
    );

    expect(result.paymentMethod, 'MERCADOPAGO_POINT');
    expect(result.pointTender, 'DEBIT');
  });

  test(
    'confirma a autorização Stripe antes de atualizar a corrida local',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(req.method, 'POST');
          expect(
            req.url.path,
            endsWith('/services/ride-1/payment-authorization'),
          );
          expect(req.headers.containsKey('authorization'), isTrue);
          return http.Response(
            jsonEncode({
              ...ride('PENDING'),
              'paymentMethod': 'CARD',
              'paymentStatus': 'AUTHORIZED',
            }),
            200,
          );
        }),
      );
      addTearDown(provider.dispose);

      final result = await provider.authorizeRidePayment('ride-1');

      expect(result.paymentMethod, 'CARD');
      expect(result.paymentStatus, 'AUTHORIZED');
      expect(provider.currentRequest?.status, 'PENDING');
    },
  );

  test(
    'altera a forma de pagamento para dinheiro e atualiza o estado local',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(req.method, 'POST');
          expect(req.url.path, endsWith('/services/ride-1/payment-method'));
          expect(req.headers.containsKey('authorization'), isTrue);
          expect(jsonDecode(req.body), {'method': 'CASH'});
          return http.Response(
            jsonEncode({
              ...ride('OFFERED'),
              'paymentMethod': 'CASH',
              'paymentStatus': 'PENDING',
            }),
            200,
          );
        }),
      );
      addTearDown(provider.dispose);

      final updated = await provider.changeRidePaymentMethod('ride-1', 'CASH');

      expect(updated.id, 'ride-1');
      expect(updated.paymentMethod, 'CASH');
      expect(provider.currentRequest?.paymentMethod, 'CASH');
      expect(provider.requests.single.paymentStatus, 'PENDING');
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

  test('consulta o orçamento de corrida no backend', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(req.url.path, endsWith('/services/quote'));
        expect(jsonDecode(req.body), {
          'category': 'carro',
          'originAddress': 'Origem',
          'originLat': -7.1,
          'originLng': -48.2,
          'destAddress': 'Destino',
          'destLat': -7.2,
          'destLng': -48.3,
          'paymentMethod': 'CASH',
        });
        return http.Response(jsonEncode({'amount': 15.75}), 200);
      }),
    );
    addTearDown(provider.dispose);

    final quote = await provider.quoteService(
      category: 'carro',
      originAddress: 'Origem',
      originLat: -7.1,
      originLng: -48.2,
      destAddress: 'Destino',
      destLat: -7.2,
      destLng: -48.3,
      paymentMethod: 'CASH',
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
