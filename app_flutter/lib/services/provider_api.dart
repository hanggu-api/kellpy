import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';
import '../modules/media/media_upload_service.dart';

class ProviderApiTransportException implements Exception {
  const ProviderApiTransportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ProviderApiOutcomeUnknownException implements Exception {
  const ProviderApiOutcomeUnknownException();

  @override
  String toString() =>
      'Não foi possível confirmar se a chegada foi registrada. Atualize a viagem antes de tentar novamente.';
}

class ProviderApi {
  static const Duration _requestTimeout = Duration(seconds: 30);

  final http.Client _client;
  final String? Function() token;
  ProviderApi({required this.token, http.Client? client})
    : _client = client ?? http.Client();

  Future<dynamic> request(
    String method,
    String path, [
    Map<String, dynamic>? body,
    Map<String, String>? headers,
  ]) async {
    final req = http.Request(method, Uri.parse('${ApiConfig.baseUrl}$path'));
    req.headers['Content-Type'] = 'application/json';
    if (headers != null) req.headers.addAll(headers);
    final value = token();
    if (value != null) req.headers['Authorization'] = 'Bearer $value';
    if (body != null) req.body = jsonEncode(body);
    try {
      final response = await (() async {
        return http.Response.fromStream(await _client.send(req));
      })().timeout(_requestTimeout);
      dynamic data;
      try {
        data = response.body.isEmpty ? null : jsonDecode(response.body);
      } catch (_) {
        throw Exception(
          'Resposta inválida do servidor (${response.statusCode}).',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          data is Map
              ? data['error'] ?? 'Falha na solicitação'
              : 'Falha na solicitação',
        );
      }
      return data;
    } on TimeoutException {
      throw const ProviderApiTransportException(
        'O servidor demorou para responder. Tente novamente.',
      );
    } on http.ClientException {
      throw const ProviderApiTransportException(
        'Sem conexão com o servidor. Verifique sua conexão.',
      );
    }
  }

  Future<Map<String, dynamic>> confirmRideArrival(String serviceId) async {
    final servicePath = '/services/${Uri.encodeComponent(serviceId)}';
    final statusPath = '$servicePath/status';

    Future<Map<String, dynamic>> submitArrival() async {
      final response = await request('POST', statusPath, {'status': 'ARRIVED'});
      if (response is! Map || response['status'] != 'ARRIVED') {
        throw Exception('O servidor não confirmou a chegada.');
      }
      return Map<String, dynamic>.from(response);
    }

    Future<Map<String, dynamic>> readCurrentService() async {
      final response = await request('GET', servicePath);
      if (response is! Map || response['status'] is! String) {
        throw Exception('Não foi possível verificar o estado da viagem.');
      }
      return Map<String, dynamic>.from(response);
    }

    try {
      return await submitArrival();
    } on ProviderApiTransportException {
      Map<String, dynamic>? current;
      try {
        current = await readCurrentService();
      } on ProviderApiTransportException {
        // The arrival endpoint is idempotent, so one retry remains safe.
      }
      if (current?['status'] == 'ARRIVED') return current!;
      if (current != null &&
          !const {'ACCEPTED', 'MISSED_PICKUP'}.contains(current['status'])) {
        throw Exception(
          'A viagem mudou de estado. Atualize a viagem antes de continuar.',
        );
      }

      try {
        return await submitArrival();
      } on ProviderApiTransportException {
        late final Map<String, dynamic> latest;
        try {
          latest = await readCurrentService();
        } on ProviderApiTransportException {
          throw const ProviderApiOutcomeUnknownException();
        }
        if (latest['status'] == 'ARRIVED') return latest;
        if (!const {'ACCEPTED', 'MISSED_PICKUP'}.contains(latest['status'])) {
          throw Exception(
            'A viagem mudou de estado. Atualize a viagem antes de continuar.',
          );
        }
        throw Exception(
          'A chegada ainda não foi registrada. Atualize o GPS e tente novamente.',
        );
      }
    }
  }

  Map<String, String> _authorizationHeaders() {
    final value = token();
    if (value == null || value.isEmpty) return {};
    return {'Authorization': 'Bearer $value'};
  }

  Future<void> uploadBytes(
    String path,
    Uint8List bytes, {
    required String contentType,
  }) async {
    try {
      final streamed = await MediaUploadService(_client).upload(
        url: Uri.parse('${ApiConfig.baseUrl}$path'),
        file: MediaUploadFile(
          contentType: contentType,
          sizeBytes: bytes.length,
          bytes: Stream.value(bytes),
        ),
        policy: MediaUploadPolicy(
          allowedContentTypes: {contentType},
          maxBytes: bytes.length,
        ),
        headers: _authorizationHeaders(),
      );
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        dynamic data;
        try {
          data = response.body.isEmpty ? null : jsonDecode(response.body);
        } on FormatException {
          data = null;
        }
        throw Exception(
          data is Map && data['error'] is String
              ? data['error']
              : 'Falha ao enviar arquivo (${response.statusCode}).',
        );
      }
    } on TimeoutException {
      throw Exception(
        'O servidor demorou para receber o arquivo. Tente novamente.',
      );
    } on http.ClientException {
      throw Exception('Sem conexão com o servidor. Verifique sua conexão.');
    }
  }

  Future<Uint8List> downloadBytes(String path) async {
    final req = http.Request('GET', Uri.parse('${ApiConfig.baseUrl}$path'))
      ..headers.addAll(_authorizationHeaders());
    try {
      final response = await http.Response.fromStream(
        await _client.send(req),
      ).timeout(_requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        dynamic data;
        try {
          data = response.body.isEmpty ? null : jsonDecode(response.body);
        } catch (_) {
          data = null;
        }
        throw Exception(
          data is Map && data['error'] is String
              ? data['error']
              : 'Falha ao carregar arquivo (${response.statusCode}).',
        );
      }
      return response.bodyBytes;
    } on TimeoutException {
      throw Exception(
        'O servidor demorou para enviar o arquivo. Tente novamente.',
      );
    } on http.ClientException {
      throw Exception('Sem conexão com o servidor. Verifique sua conexão.');
    }
  }

  void dispose() => _client.close();
}
