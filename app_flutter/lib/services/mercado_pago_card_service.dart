import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';

class MercadoPagoCardApiException implements Exception {
  const MercadoPagoCardApiException({
    required this.statusCode,
    required this.message,
    this.code,
  });

  final int statusCode;
  final String message;
  final String? code;

  @override
  String toString() => message;
}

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
    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(response.body);
      body = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } on FormatException {
      if (response.statusCode >= 200 && response.statusCode < 300) rethrow;
      body = const {};
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MercadoPagoCardApiException(
        statusCode: response.statusCode,
        code: body['code'] is String ? body['code'] as String : null,
        message:
            body['error']?.toString() ??
            'O servidor não confirmou o resultado da operação.',
      );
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
    required String cardholderName,
    required String identificationNumber,
    required String idempotencyKey,
  }) async {
    final response = await _client
        .post(
          _uri('/cards'),
          headers: {..._headers, 'Idempotency-Key': idempotencyKey},
          body: jsonEncode({
            'token': token,
            'paymentMethodId': paymentMethodId,
            'cardholderName': cardholderName,
            'identificationNumber': identificationNumber,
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

  Future<Map<String, dynamic>> useCashAfterRideCardDecline(
    String serviceId,
  ) async {
    final response = await _client
        .post(_uri('/rides/$serviceId/cash-fallback'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    return _decode(response);
  }

  void close() => _client.close();
}
