import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';
import '../modules/media/media_upload_service.dart';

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
      throw Exception('O servidor demorou para responder. Tente novamente.');
    } on http.ClientException {
      throw Exception('Sem conexão com o servidor. Verifique sua conexão.');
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
