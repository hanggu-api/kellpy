import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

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

class _RecordingClient extends http.BaseClient {
  _RecordingClient(this.onRequest);

  final Future<http.StreamedResponse> Function(http.BaseRequest) onRequest;
  http.BaseRequest? request;
  List<int> requestBody = const [];
  final List<String> methods = [];
  final List<String> paths = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    this.request = request;
    methods.add(request.method);
    paths.add(request.url.path);
    requestBody = await request.finalize().fold<List<int>>(
      [],
      (collected, chunk) => collected..addAll(chunk),
    );
    return onRequest(request);
  }
}

http.StreamedResponse _jsonResponse(
  Map<String, dynamic> body, {
  int statusCode = 200,
}) => http.StreamedResponse(
  Stream.value(utf8.encode(jsonEncode(body))),
  statusCode,
  headers: {'content-type': 'application/json'},
);

void main() {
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

  test(
    'envia arquivo binário com token e metadados de tamanho e tipo',
    () async {
      final client = _RecordingClient(
        (_) async =>
            http.StreamedResponse(const Stream<List<int>>.empty(), 201),
      );
      final api = ProviderApi(token: () => 'token-test', client: client);
      final bytes = Uint8List.fromList([1, 2, 3, 4]);

      await api.uploadBytes(
        '/services/test/chat/media/upload',
        bytes,
        contentType: 'audio/mpeg',
      );

      expect(client.request?.headers['Authorization'], 'Bearer token-test');
      expect(client.request?.headers['Content-Type'], 'audio/mpeg');
      expect(client.requestBody, bytes);
    },
  );

  test('baixa mídia protegida usando o token e preserva os bytes', () async {
    final bytes = Uint8List.fromList([5, 6, 7]);
    final client = _RecordingClient(
      (_) async => http.StreamedResponse(
        Stream.value(bytes),
        200,
        headers: {'content-type': 'image/jpeg'},
      ),
    );
    final api = ProviderApi(token: () => 'token-test', client: client);

    final result = await api.downloadBytes('/services/test/chat/media/test');

    expect(client.request?.headers['Authorization'], 'Bearer token-test');
    expect(result, bytes);
  });

  test(
    'reconcilia a chegada já registrada após uma falha de transporte',
    () async {
      final client = _RecordingClient((request) async {
        if (request.method == 'POST') {
          throw http.ClientException('connection dropped');
        }
        return _jsonResponse({'id': 'ride-1', 'status': 'ARRIVED'});
      });
      final api = ProviderApi(token: () => 'token-test', client: client);

      final result = await api.confirmRideArrival('ride-1');

      expect(result['status'], 'ARRIVED');
      expect(client.methods, ['POST', 'GET']);
      expect(client.paths, [
        '/api/v1/services/ride-1/status',
        '/api/v1/services/ride-1',
      ]);
    },
  );

  test(
    'repete a confirmação uma vez quando a consulta mostra a corrida ativa',
    () async {
      var postCount = 0;
      final client = _RecordingClient((request) async {
        if (request.method == 'GET') {
          return _jsonResponse({'id': 'ride-1', 'status': 'ACCEPTED'});
        }
        postCount += 1;
        if (postCount == 1) {
          throw http.ClientException('connection dropped');
        }
        return _jsonResponse({'id': 'ride-1', 'status': 'ARRIVED'});
      });
      final api = ProviderApi(token: () => 'token-test', client: client);

      final result = await api.confirmRideArrival('ride-1');

      expect(result['status'], 'ARRIVED');
      expect(client.methods, ['POST', 'GET', 'POST']);
    },
  );

  test(
    'expõe resultado incerto se a chegada e a reconciliação falharem',
    () async {
      final client = _RecordingClient((request) async {
        throw http.ClientException('connection dropped');
      });
      final api = ProviderApi(token: () => 'token-test', client: client);

      await expectLater(
        api.confirmRideArrival('ride-1'),
        throwsA(isA<ProviderApiOutcomeUnknownException>()),
      );

      expect(client.methods, ['POST', 'GET', 'POST', 'GET']);
    },
  );

  test(
    'não repete a chegada quando o servidor rejeita a confirmação',
    () async {
      final client = _RecordingClient(
        (_) async => _jsonResponse({
          'error': 'Você ainda está distante do ponto de embarque',
        }, statusCode: 409),
      );
      final api = ProviderApi(token: () => 'token-test', client: client);

      await expectLater(
        api.confirmRideArrival('ride-1'),
        throwsA(
          predicate(
            (error) =>
                error is Exception &&
                error.toString().contains('distante do ponto de embarque'),
          ),
        ),
      );

      expect(client.methods, ['POST']);
    },
  );
}
