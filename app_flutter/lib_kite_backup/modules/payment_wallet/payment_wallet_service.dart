import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../constants/api_config.dart';
import 'payment_wallet_models.dart';

class PaymentWalletException implements Exception {
  const PaymentWalletException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class PaymentWalletService {
  PaymentWalletService({required this.tokenProvider, http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static const _requestTimeout = Duration(seconds: 30);

  final String? Function() tokenProvider;
  final http.Client _client;
  final bool _ownsClient;

  Future<PaymentAccountCollection> getAccounts({
    required String context,
    String? storeId,
  }) async {
    final json = await _get('/payment-accounts/me', {
      'context': context,
      ...?storeId == null ? null : {'storeId': storeId},
    });
    final accounts = PaymentAccountCollection.fromJson(json);
    if (accounts.context != context) {
      throw const FormatException(
        'O contexto das contas não corresponde à solicitação.',
      );
    }
    return accounts;
  }

  Future<WalletSnapshot> getSnapshot({
    required String context,
    String? storeId,
  }) async {
    final json = await _get('/wallets/me', {
      'context': context,
      ...?storeId == null ? null : {'storeId': storeId},
    });
    final snapshot = WalletSnapshot.fromJson(json);
    if (!snapshot.walletId.startsWith('wallet_${context}_')) {
      throw const FormatException(
        'O contexto do resumo não corresponde à solicitação.',
      );
    }
    return snapshot;
  }

  Future<WalletEntryPage> getEntries({
    required String context,
    String? storeId,
    String? cursor,
    int limit = 20,
  }) async {
    final json = await _get('/wallets/me/entries', {
      'context': context,
      ...?storeId == null ? null : {'storeId': storeId},
      ...?cursor == null ? null : {'cursor': cursor},
      'limit': '$limit',
    });
    return WalletEntryPage.fromJson(json);
  }

  Future<WalletPayoutPage> getPayouts({
    required String context,
    String? storeId,
    String? cursor,
    int limit = 20,
  }) async {
    final json = await _get('/wallets/me/payouts', {
      'context': context,
      ...?storeId == null ? null : {'storeId': storeId},
      ...?cursor == null ? null : {'cursor': cursor},
      'limit': '$limit',
    });
    return WalletPayoutPage.fromJson(json);
  }

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String> queryParameters,
  ) async {
    final request = http.Request(
      'GET',
      Uri.parse(
        '${ApiConfig.baseUrl}$path',
      ).replace(queryParameters: queryParameters),
    )..headers['Accept'] = 'application/json';
    final token = tokenProvider();
    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }

    try {
      final response = await http.Response.fromStream(
        await _client.send(request),
      ).timeout(_requestTimeout);
      Object? decoded;
      try {
        decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      } on FormatException {
        throw PaymentWalletException(
          'Resposta inválida do servidor (${response.statusCode}).',
          statusCode: response.statusCode,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = decoded is Map && decoded['error'] is String
            ? decoded['error'] as String
            : 'Não foi possível carregar os dados financeiros.';
        throw PaymentWalletException(message, statusCode: response.statusCode);
      }
      if (decoded is! Map) {
        throw const FormatException('Resposta financeira inválida.');
      }
      return Map<String, dynamic>.from(decoded);
    } on TimeoutException {
      throw const PaymentWalletException(
        'O servidor demorou para responder. Tente novamente.',
      );
    } on http.ClientException {
      throw const PaymentWalletException(
        'Sem conexão com o servidor. Verifique sua conexão.',
      );
    }
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
