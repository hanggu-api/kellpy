import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';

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

  Future<String> getOnlinePaymentGateway() async {
    final result = await request('GET', '/payments/pagbank/checkout-config');
    if (result is! Map ||
        (result['gateway'] != 'MERCADOPAGO' &&
            result['gateway'] != 'PAGBANK')) {
      throw const FormatException('Gateway de pagamento inválido no servidor.');
    }
    return result['gateway'] as String;
  }

  void dispose() => _client.close();
}
