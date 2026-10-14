import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flowai/services/provider_api.dart';

class _SlowButValidClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await Future.delayed(const Duration(seconds: 20));

    final body = jsonEncode({'ok': true, 'status': 'ok'});
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  test('carrega o gateway ativo autenticando a chamada ao backend', () async {
    final api = ProviderApi(
      token: () => 'token-test',
      client: MockClient((request) async {
        expect(request.url.path, endsWith('/payments/pagbank/checkout-config'));
        expect(request.headers['Authorization'], 'Bearer token-test');
        return http.Response(jsonEncode({'gateway': 'PAGBANK'}), 200);
      }),
    );

    expect(await api.getOnlinePaymentGateway(), 'PAGBANK');
    api.dispose();
  });

  test(
    'aceita resposta válida mesmo quando o backend demora mais que 15 segundos',
    () async {
      final api = ProviderApi(
        token: () => 'token-test',
        client: _SlowButValidClient(),
      );

      final response = await api.request('POST', '/services/test/payment', {
        'method': 'CASH',
      });

      expect(response, {'ok': true, 'status': 'ok'});
    },
  );
}
