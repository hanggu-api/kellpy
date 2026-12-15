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

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    this.request = request;
    requestBody = await request.finalize().fold<List<int>>(
      [],
      (collected, chunk) => collected..addAll(chunk),
    );
    return onRequest(request);
  }
}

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
}
