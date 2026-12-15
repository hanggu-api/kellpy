import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';

class PagarmePaymentService {
  PagarmePaymentService(this._tokenProvider, {http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  final String? Function() _tokenProvider;
  final http.Client _client;
  final bool _ownsClient;

  Map<String, String> get _headers {
    final token = _tokenProvider();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Uri _apiUri(String path) => Uri.parse('${ApiConfig.baseUrl}$path');

  Map<String, dynamic> _decode(http.Response response, String fallback) {
    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(response.body);
      body = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } on FormatException {
      body = const {};
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PagarmePaymentException(
        body['error'] is String ? body['error'] as String : fallback,
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> publicConfig() async {
    final response = await _client
        .get(_apiUri('/payments/public-config'))
        .timeout(const Duration(seconds: 12));
    final body = _decode(
      response,
      'Não foi possível carregar o pagamento por cartão.',
    );
    final config = body['pagarme'];
    return config is Map<String, dynamic> ? config : const {};
  }

  Future<Map<String, dynamic>> getCard() async {
    final response = await _client
        .get(_apiUri('/payments/pagarme/cards'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    return _decode(response, 'Não foi possível consultar o cartão salvo.');
  }

  Future<String> tokenizeCard({
    required String publicKey,
    required String number,
    required String holderName,
    required int expirationMonth,
    required int expirationYear,
    required String securityCode,
  }) async {
    final response = await _client
        .post(
          Uri.https('api.pagar.me', '/core/v5/tokens', {'appId': publicKey}),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'type': 'card',
            'card': {
              'number': number,
              'holder_name': holderName,
              'exp_month': expirationMonth,
              'exp_year': expirationYear,
              'cvv': securityCode,
            },
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const PagarmePaymentException(
        'Não foi possível validar o cartão. Confira os dados e tente novamente.',
      );
    }
    final decoded = jsonDecode(response.body);
    final token = decoded is Map<String, dynamic> ? decoded['id'] : null;
    if (token is! String || token.length < 8 || token.length > 500) {
      throw const PagarmePaymentException(
        'O provedor não retornou um token de cartão válido.',
      );
    }
    return token;
  }

  Future<Map<String, dynamic>> saveCard({
    required String token,
    required String idempotencyKey,
  }) async {
    final response = await _client
        .post(
          _apiUri('/payments/pagarme/cards'),
          headers: {..._headers, 'Idempotency-Key': idempotencyKey},
          body: jsonEncode({'token': token}),
        )
        .timeout(const Duration(seconds: 25));
    return _decode(response, 'Não foi possível salvar o cartão.');
  }

  Future<void> removeCard() async {
    final response = await _client
        .delete(_apiUri('/payments/pagarme/cards'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 204) {
      _decode(response, 'Não foi possível remover o cartão salvo.');
    }
  }

  Future<Map<String, dynamic>> recipientStatus() async {
    final response = await _client
        .get(_apiUri('/payments/pagarme/provider/recipient'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    return _decode(
      response,
      'Não foi possível consultar o cadastro de recebimento.',
    );
  }

  Future<Map<String, dynamic>> createRecipient(
    Map<String, dynamic> details,
  ) async {
    final response = await _client
        .post(
          _apiUri('/payments/pagarme/provider/recipient'),
          headers: _headers,
          body: jsonEncode(details),
        )
        .timeout(const Duration(seconds: 30));
    return _decode(response, 'Não foi possível enviar o cadastro ao Pagar.me.');
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

class PagarmePaymentException implements Exception {
  const PagarmePaymentException(this.message);

  final String message;

  @override
  String toString() => message;
}
