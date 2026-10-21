import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';

class MercadoPagoCardService {
  MercadoPagoCardService(this._tokenProvider, {http.Client? client})
    : _client = client ?? http.Client();

  final String? Function() _tokenProvider;
  final http.Client _client;

  Map<String, String> get _headers {
    final token = _tokenProvider();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Uri _uri(String path) =>
      Uri.parse('${ApiConfig.baseUrl}/payments/mercadopago-card$path');

  Map<String, dynamic> _decode(http.Response response) {
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível concluir a operação.');
    }
    return body;
  }

  Future<Map<String, dynamic>> availability() async {
    final response = await _client
        .get(_uri('/availability'), headers: _headers)
        .timeout(const Duration(seconds: 12));
    return _decode(response);
  }

  Future<Map<String, dynamic>> getCard() async {
    final response = await _client
        .get(_uri('/cards'), headers: _headers)
        .timeout(const Duration(seconds: 12));
    return _decode(response);
  }

  Future<Map<String, dynamic>> saveCard({
    required String token,
    required String paymentMethodId,
    required String idempotencyKey,
  }) async {
    final response = await _client
        .post(
          _uri('/cards'),
          headers: {..._headers, 'Idempotency-Key': idempotencyKey},
          body: jsonEncode({
            'token': token,
            'paymentMethodId': paymentMethodId,
          }),
        )
        .timeout(const Duration(seconds: 25));
    return _decode(response);
  }

  Future<void> removeCard() async {
    final response = await _client
        .delete(_uri('/cards'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 204) _decode(response);
  }

  Future<Map<String, dynamic>> payRide({
    required String serviceId,
    required String cardId,
    required String cardToken,
    required String paymentMethodId,
    required String identificationNumber,
    required String idempotencyKey,
  }) async {
    final response = await _client
        .post(
          _uri('/rides/$serviceId/payment'),
          headers: {..._headers, 'Idempotency-Key': idempotencyKey},
          body: jsonEncode({
            'cardId': cardId,
            'cardToken': cardToken,
            'paymentMethodId': paymentMethodId,
            'identificationNumber': identificationNumber,
          }),
        )
        .timeout(const Duration(seconds: 30));
    return _decode(response);
  }

  Future<Map<String, dynamic>> ridePaymentStatus(String serviceId) async {
    final response = await _client
        .get(_uri('/rides/$serviceId/payment'), headers: _headers)
        .timeout(const Duration(seconds: 18));
    return _decode(response);
  }

  void close() => _client.close();
}
