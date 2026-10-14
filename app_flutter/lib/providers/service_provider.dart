import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_stripe/flutter_stripe.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../constants/api_config.dart';
import '../models/service_model.dart';
import '../services/active_service_storage.dart';
import '../utils/app_logger.dart';

class CardPreauthorizationFailure implements Exception {
  final String serviceId;
  final String message;

  const CardPreauthorizationFailure({
    required this.serviceId,
    required this.message,
  });

  @override
  String toString() => message;
}

class ServiceNotFoundException implements Exception {
  final String serviceId;

  const ServiceNotFoundException(this.serviceId);

  @override
  String toString() => 'A corrida não foi encontrada.';
}

class MercadoPagoCardRequestException implements Exception {
  final String operation;
  final int statusCode;
  final String requestId;
  final String? upstreamRequestId;
  final String? upstreamCode;
  final String? upstreamMessage;
  final String? sandboxCustomerEmail;
  final String? upstreamResponse;
  final Map<String, dynamic>? upstreamRequest;
  final String message;

  const MercadoPagoCardRequestException({
    required this.operation,
    required this.statusCode,
    required this.requestId,
    required this.message,
    this.upstreamRequestId,
    this.upstreamCode,
    this.upstreamMessage,
    this.sandboxCustomerEmail,
    this.upstreamResponse,
    this.upstreamRequest,
  });

  @override
  String toString() {
    final details = [
      'HTTP $statusCode',
      'operação=$operation',
      if (upstreamCode != null) 'código=$upstreamCode',
      if (upstreamMessage != null) 'Mercado Pago=$upstreamMessage',
      if (sandboxCustomerEmail != null) 'e-mail sandbox=$sandboxCustomerEmail',
      'referência=$requestId',
      if (upstreamRequestId != null)
        'referência Mercado Pago=$upstreamRequestId',
    ];
    return '$message (${details.join(' | ')})';
  }
}

class ServiceProvider with ChangeNotifier {
  final String? Function()? _tokenProvider;
  final String? Function()? _userIdProvider;
  final List<ServiceRequest> _requests = [];
  ServiceRequest? _currentRequest;
  String? _sessionUserId;
  int _sessionGeneration = 0;
  bool _disposed = false;
  bool _loading = false;
  String? _error;

  final http.Client _client;
  final Duration requestTimeout;
  final Map<String, Future<ServiceRequest?>> _refreshRequests = {};
  final Map<String, String> _pagBankIdempotencyKeys = {};

  ServiceProvider(
    this._tokenProvider, {
    this._userIdProvider,
    http.Client? client,
    this.requestTimeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client(),
       _sessionUserId = _userIdProvider?.call();

  @override
  void dispose() {
    _disposed = true;
    _client.close();
    super.dispose();
  }

  void synchronizeSession(String? userId) {
    if (_sessionUserId == userId) return;
    _sessionUserId = userId;
    _sessionGeneration++;
    _requests.clear();
    _currentRequest = null;
    _refreshRequests.clear();
    _pagBankIdempotencyKeys.clear();
    _loading = false;
    _error = null;
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
  }

  List<ServiceRequest> get requests => _requests;
  ServiceRequest? get currentRequest => _currentRequest;
  bool get loading => _loading;
  String? get error => _error;

  Future<void> loadServices() async {
    final generation = _sessionGeneration;
    final resp = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/services'),
      headers: _headers,
    );
    if (generation != _sessionGeneration) return;
    if (resp.statusCode != 200) {
      throw Exception('Não foi possível carregar o histórico de viagens');
    }
    final data = jsonDecode(resp.body) as List;
    _requests
      ..clear()
      ..addAll(
        data.map(
          (item) => ServiceRequest.fromJson(item as Map<String, dynamic>),
        ),
      );
    notifyListeners();
  }

  Future<ServiceRequest?> restoreActiveService() async {
    final generation = _sessionGeneration;
    final userId = _userIdProvider?.call();
    if (userId == null || userId.isEmpty) return null;
    final serviceId = await ActiveServiceStorage.read(userId);
    if (generation != _sessionGeneration) return null;
    if (serviceId == null || serviceId.isEmpty) return null;

    ServiceRequest? request;
    try {
      request = await refreshService(serviceId);
    } on ServiceNotFoundException {
      return null;
    }
    if (generation != _sessionGeneration) return null;
    if (request == null || !_isActive(request.status)) {
      await _clearPersistedActiveService(userId: userId);
      if (request != null && _currentRequest?.id == request.id) {
        _currentRequest = null;
        notifyListeners();
      }
      return null;
    }
    return request;
  }

  bool _isActive(String status) => const [
    'PAYMENT_AUTHORIZING',
    'PENDING',
    'OFFERED',
    'ACCEPTED',
    'MISSED_PICKUP',
    'ARRIVED',
    'IN_PROGRESS',
  ].contains(status);

  Future<void> _persistActiveService(String serviceId, {String? userId}) async {
    final activeUserId = userId ?? _userIdProvider?.call();
    if (activeUserId != null && activeUserId.isNotEmpty) {
      await ActiveServiceStorage.save(activeUserId, serviceId);
    }
  }

  Future<void> _clearPersistedActiveService({
    String? serviceId,
    String? userId,
  }) async {
    final activeUserId = userId ?? _userIdProvider?.call();
    if (activeUserId != null && activeUserId.isNotEmpty) {
      if (serviceId == null ||
          await ActiveServiceStorage.read(activeUserId) == serviceId) {
        await ActiveServiceStorage.clear(activeUserId);
      }
    }
  }

  Map<String, String> get _headers {
    final token = _tokenProvider?.call();
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<ServiceRequest> createService({
    required String title,
    required String category,
    required String originAddress,
    required double originLat,
    required double originLng,
    required String destAddress,
    required double destLat,
    required double destLng,
    required String paymentMethod,
    String? idempotencyKey,
    String? pixPrepaymentId,
  }) async {
    final generation = _sessionGeneration;
    final requestUserId = _userIdProvider?.call();
    _loading = true;
    _error = null;
    notifyListeners();

    log(
      'SERVICE: Creating service - title=$title, category=$category',
      name: 'ServiceProvider',
    );
    final sw = Stopwatch()..start();

    try {
      final payload = <String, dynamic>{
        'title': title,
        'category': category,
        'originAddress': originAddress,
        'originLat': originLat,
        'originLng': originLng,
        'destAddress': destAddress,
        'destLat': destLat,
        'destLng': destLng,
        'paymentMethod': paymentMethod,
        'pixPrepaymentId': ?pixPrepaymentId,
      };
      final resp = await _client
          .post(
            Uri.parse('${ApiConfig.baseUrl}/services'),
            headers: {
              ..._headers,
              if (idempotencyKey case final value? when value.trim().isNotEmpty)
                'Idempotency-Key': value.trim(),
            },
            body: jsonEncode(payload),
          )
          .timeout(requestTimeout);
      if (generation != _sessionGeneration) {
        throw StateError('A sessão mudou durante a solicitação da corrida');
      }

      sw.stop();
      log(
        'SERVICE: Create response - status=${resp.statusCode}, ${sw.elapsedMilliseconds}ms',
        name: 'ServiceProvider',
      );

      if (resp.statusCode != 201 && resp.statusCode != 200) {
        final decoded = jsonDecode(resp.body);
        final errorBody = decoded is Map<String, dynamic>
            ? decoded
            : <String, dynamic>{};
        final err = errorBody['error'] ?? 'Erro ao solicitar';
        log(
          'SERVICE: Create FAILED - $err',
          name: 'ServiceProvider',
          error: err,
        );
        if (errorBody['code'] == 'CARD_PREAUTHORIZATION_FAILED' &&
            errorBody['serviceId'] is String) {
          throw CardPreauthorizationFailure(
            serviceId: errorBody['serviceId'] as String,
            message: err.toString(),
          );
        }
        throw Exception(err);
      }

      final responseBody = jsonDecode(resp.body) as Map<String, dynamic>;
      final request = ServiceRequest.fromJson(responseBody);
      _currentRequest = request;
      _requests.insert(0, request);
      await _persistActiveService(request.id, userId: requestUserId);
      log(
        'SERVICE: Created successfully - status=${request.status}',
        name: 'ServiceProvider',
      );
      notifyListeners();
      return request;
    } catch (e) {
      if (generation == _sessionGeneration) {
        _error = e.toString();
        log('SERVICE: Exception - $e', name: 'ServiceProvider', error: e);
      }
      rethrow;
    } finally {
      if (generation == _sessionGeneration) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<ServiceRequest> changeRidePaymentMethod(
    String serviceId,
    String method,
  ) async {
    if (!const {
      'CARD',
      'PIX',
      'CASH',
      'PAGBANK_PIX',
      'PAGBANK_CARD',
    }.contains(method)) {
      throw ArgumentError.value(
        method,
        'method',
        'Forma de pagamento inválida',
      );
    }
    final generation = _sessionGeneration;
    final requestUserId = _userIdProvider?.call();
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/payment-method'),
          headers: _headers,
          body: jsonEncode({'method': method}),
        )
        .timeout(requestTimeout);
    if (generation != _sessionGeneration) {
      throw StateError('A sessão mudou durante a alteração do pagamento');
    }

    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível alterar o pagamento');
    }

    final updated = ServiceRequest.fromJson(body);
    final index = _requests.indexWhere((request) => request.id == serviceId);
    if (index >= 0) {
      _requests[index] = updated;
    } else {
      _requests.insert(0, updated);
    }
    _currentRequest = updated;
    notifyListeners();
    if (_isActive(updated.status)) {
      await _persistActiveService(updated.id, userId: requestUserId);
    } else {
      await _clearPersistedActiveService(
        serviceId: updated.id,
        userId: requestUserId,
      );
    }
    return updated;
  }

  Future<Map<String, dynamic>> quoteService({
    required String category,
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
    required String paymentMethod,
  }) async {
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}/services/quote'),
          headers: _headers,
          body: jsonEncode({
            'category': category,
            'originLat': originLat,
            'originLng': originLng,
            'destLat': destLat,
            'destLng': destLng,
            'paymentMethod': paymentMethod,
          }),
        )
        .timeout(requestTimeout);
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível estimar o valor da corrida',
      );
    }
    return body;
  }

  Future<void> updateStatus(
    String serviceId,
    String status, {
    String? reason,
  }) async {
    final generation = _sessionGeneration;
    final requestUserId = _userIdProvider?.call();
    log(
      'SERVICE: Updating status - id=$serviceId, status=$status',
      name: 'ServiceProvider',
    );

    final payload = <String, dynamic>{'status': status};
    if (reason != null && reason.trim().isNotEmpty) {
      payload['reason'] = reason.trim();
    }

    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/status'),
      headers: _headers,
      body: jsonEncode(payload),
    );
    if (generation != _sessionGeneration) return;

    log(
      'SERVICE: Update status response - ${resp.statusCode}',
      name: 'ServiceProvider',
    );

    if (resp.statusCode != 200) {
      final err = jsonDecode(resp.body)['error'] ?? 'Erro ao atualizar';
      log('SERVICE: Update FAILED - $err', name: 'ServiceProvider', error: err);
      throw Exception(err);
    }

    final updated = ServiceRequest.fromJson(jsonDecode(resp.body));
    _currentRequest = updated;
    final index = _requests.indexWhere((r) => r.id == serviceId);
    if (index >= 0) {
      _requests[index] = updated;
    } else {
      _requests.insert(0, updated);
    }
    notifyListeners();
    if (status == 'CANCELLED' || status == 'COMPLETED' || status == 'EXPIRED') {
      // O cancelamento encerra a corrida mesmo que a resposta antiga do
      // backend venha sem o status normalizado no modelo Flutter.
      await _clearPersistedActiveService(serviceId: serviceId);
    } else if (_isActive(updated.status)) {
      await _persistActiveService(updated.id, userId: requestUserId);
    } else {
      await _clearPersistedActiveService(
        serviceId: updated.id,
        userId: requestUserId,
      );
    }
  }

  Future<void> cancelService(String serviceId, {String? reason}) async {
    await updateStatus(serviceId, 'CANCELLED', reason: reason);
  }

  void updateDriverLocationLocally(
    String serviceId,
    double lat,
    double lng, {
    double? speedKmh,
    DateTime? locationUpdatedAt,
  }) {
    final index = _requests.indexWhere((r) => r.id == serviceId);
    if (index >= 0) {
      final req = _requests[index];
      if (req.assignedDriver != null) {
        _requests[index] = req.copyWith(
          assignedDriver: req.assignedDriver!.copyWith(
            lat: lat,
            lng: lng,
            speedKmh: speedKmh,
            locationUpdatedAt: locationUpdatedAt,
          ),
        );
        if (_currentRequest?.id == serviceId) {
          _currentRequest = _requests[index];
        }
        notifyListeners();
      }
    }
  }

  /// Recarrega uma corrida para refletir aceite e avanço do motorista.
  /// O simulador atualiza o banco diretamente, então o polling complementa
  /// o WebSocket sem exigir um segundo aparelho para testar o fluxo.
  Future<ServiceRequest?> refreshService(String serviceId) {
    final inFlight = _refreshRequests[serviceId];
    if (inFlight != null) return inFlight;

    late final Future<ServiceRequest?> refresh;
    refresh = _refreshService(serviceId).whenComplete(() {
      if (identical(_refreshRequests[serviceId], refresh)) {
        _refreshRequests.remove(serviceId);
      }
    });
    _refreshRequests[serviceId] = refresh;
    return refresh;
  }

  Future<ServiceRequest?> _refreshService(String serviceId) async {
    final generation = _sessionGeneration;
    final requestUserId = _userIdProvider?.call();
    final abort = Completer<void>();
    final request = http.AbortableRequest(
      'GET',
      Uri.parse('${ApiConfig.baseUrl}/services/$serviceId'),
      abortTrigger: abort.future,
    )..headers.addAll(_headers);
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(
          requestTimeout,
          onTimeout: () {
            if (!abort.isCompleted) abort.complete();
            throw TimeoutException(
              'A atualização da viagem expirou',
              requestTimeout,
            );
          },
        );
    if (generation != _sessionGeneration) return null;
    if (response.statusCode != 200) {
      if (response.statusCode == 404) {
        await _clearPersistedActiveService(userId: requestUserId);
        final hadCachedRequest = _requests.any(
          (request) => request.id == serviceId,
        );
        _requests.removeWhere((request) => request.id == serviceId);
        final hadCurrentRequest = _currentRequest?.id == serviceId;
        if (hadCurrentRequest) _currentRequest = null;
        if (hadCachedRequest || hadCurrentRequest) notifyListeners();
        throw ServiceNotFoundException(serviceId);
      }
      return null;
    }

    final updated = ServiceRequest.fromJson(jsonDecode(response.body));
    final index = _requests.indexWhere((request) => request.id == serviceId);
    if (index >= 0) {
      _requests[index] = updated;
    } else {
      _requests.insert(0, updated);
    }
    if (_currentRequest?.id == serviceId || _currentRequest == null) {
      _currentRequest = updated;
    }
    notifyListeners();
    if (_isActive(updated.status)) {
      await _persistActiveService(updated.id, userId: requestUserId);
    } else {
      await _clearPersistedActiveService(
        serviceId: updated.id,
        userId: requestUserId,
      );
    }
    return updated;
  }

  Future<void> submitReview(
    String serviceId,
    int rating,
    String? comment, {
    bool asProvider = false,
  }) async {
    log(
      'SERVICE: Submitting review - serviceId=$serviceId, rating=$rating',
      name: 'ServiceProvider',
    );

    final payload = <String, dynamic>{'rating': rating};
    if (asProvider) payload['subject'] = 'PROVIDER_TO_CLIENT';
    if (comment != null && comment.trim().isNotEmpty) {
      payload['comment'] = comment.trim();
    }

    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/review'),
      headers: _headers,
      body: jsonEncode(payload),
    );

    log(
      'SERVICE: Review response - ${resp.statusCode}',
      name: 'ServiceProvider',
    );

    // Backend retorna 201 (Created) em sucesso — qualquer 2xx é válido.
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception(jsonDecode(resp.body)['error'] ?? 'Erro ao avaliar');
    }
  }

  Future<Map<String, dynamic>> createPaymentCheckout(
    String serviceId, {
    String? idempotencyKey,
    String? requestId,
  }) async {
    final stopwatch = Stopwatch()..start();
    AppLogger.info(
      'PaymentCheckout',
      '→ POST /payments/checkout/$serviceId requestId=${requestId ?? 'none'}',
    );
    try {
      final response = await _client.post(
        Uri.parse('${ApiConfig.baseUrl}/payments/checkout/$serviceId'),
        headers: {
          ..._headers,
          'Idempotency-Key': idempotencyKey ?? 'ride:$serviceId:checkout',
          if (requestId != null && requestId.isNotEmpty)
            'X-Request-Id': requestId,
        },
        body: jsonEncode(const <String, dynamic>{}),
      );
      stopwatch.stop();
      final decoded = jsonDecode(response.body);
      final body = decoded is Map<String, dynamic>
          ? decoded
          : <String, dynamic>{};
      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.error(
          'PaymentCheckout',
          '← HTTP ${response.statusCode} (${stopwatch.elapsedMilliseconds}ms), requestId=$requestId, code=${body['code'] ?? 'none'}, error=${body['error'] ?? 'sem detalhe'}',
        );
        throw Exception(
          body['error'] ?? 'Não foi possível iniciar o pagamento',
        );
      }

      AppLogger.info(
        'PaymentCheckout',
        '← HTTP ${response.statusCode} (${stopwatch.elapsedMilliseconds}ms), requestId=$requestId, paymentStatus=${body['paymentStatus'] ?? 'unknown'}, orderId=${body['orderId'] ?? 'none'}, paymentId=${body['paymentId'] ?? 'none'}',
      );
      return body;
    } catch (error, stack) {
      if (stopwatch.isRunning) stopwatch.stop();
      AppLogger.error(
        'PaymentCheckout',
        'Exceção no checkout após ${stopwatch.elapsedMilliseconds}ms, requestId=$requestId',
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  Future<String> getStripePublishableKey() async {
    final config = await getStripePaymentConfig();
    final publicKey = config['publishableKey'];
    if (publicKey is! String || publicKey.isEmpty) {
      throw Exception('Pagamento com cartão não está configurado');
    }
    return publicKey;
  }

  Future<Map<String, dynamic>> getStripePaymentConfig() async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/payments/public-config'),
      headers: _headers,
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível carregar o pagamento seguro',
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> getMercadoPagoPaymentConfig() async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/payments/mercadopago/public-config'),
      headers: _headers,
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ??
            'Não foi possível verificar os pagamentos Mercado Pago',
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> getMercadoPagoSavedCardConfig() async {
    final requestId = const Uuid().v4();
    AppLogger.info(
      'MercadoPagoCard',
      '→ GET cards/config | referência=$requestId',
    );
    final response = await _client
        .get(
          Uri.parse('${ApiConfig.baseUrl}/payments/mercadopago/cards/config'),
          headers: {..._headers, 'X-Request-Id': requestId},
        )
        .timeout(requestTimeout);
    AppLogger.info(
      'MercadoPagoCard',
      '← GET cards/config | HTTP ${response.statusCode} | referência=$requestId',
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível verificar a carteira Mercado Pago',
      );
    }
    if (body['enabled'] == true &&
        (body['publicKey'] is! String ||
            (body['publicKey'] as String).isEmpty)) {
      throw const FormatException('Chave pública Mercado Pago inválida');
    }
    AppLogger.info(
      'MercadoPagoCard',
      'configuração carregada | enabled=${body['enabled'] == true} | sandbox=${body['sandboxMode'] == true} | reason=${body['reason'] ?? 'none'} | referência=$requestId',
    );
    return body;
  }

  Future<List<Map<String, dynamic>>> getMercadoPagoSavedCards() async {
    final requestId = const Uuid().v4();
    AppLogger.info('MercadoPagoCard', '→ GET cards | referência=$requestId');
    final response = await _client
        .get(
          Uri.parse('${ApiConfig.baseUrl}/payments/mercadopago/cards'),
          headers: {..._headers, 'X-Request-Id': requestId},
        )
        .timeout(requestTimeout);
    AppLogger.info(
      'MercadoPagoCard',
      '← GET cards | HTTP ${response.statusCode} | referência=$requestId',
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _mercadoPagoCardRequestException(
        response,
        body,
        operation: 'cards_list',
        requestId: requestId,
      );
    }
    if (body['cards'] is! List) {
      throw const FormatException('Resposta de cartões Mercado Pago inválida');
    }
    return (body['cards'] as List).whereType<Map<String, dynamic>>().toList(
      growable: false,
    );
  }

  Future<Map<String, dynamic>> saveMercadoPagoCard({
    required String tokenizedCard,
    required bool consent,
    String? diagnosticRequestId,
  }) async {
    if (!consent) {
      throw ArgumentError.value(
        consent,
        'consent',
        'Consentimento obrigatório',
      );
    }
    final requestId = diagnosticRequestId ?? const Uuid().v4();
    AppLogger.info(
      'MercadoPagoCard',
      '→ POST cards | token presente (valor omitido) | referência=$requestId',
    );
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}/payments/mercadopago/cards'),
          headers: {..._headers, 'X-Request-Id': requestId},
          body: jsonEncode({'token': tokenizedCard, 'consent': consent}),
        )
        .timeout(requestTimeout);
    AppLogger.info(
      'MercadoPagoCard',
      '← POST cards | HTTP ${response.statusCode} | referência=$requestId',
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _mercadoPagoCardRequestException(
        response,
        body,
        operation: 'card_save',
        requestId: requestId,
      );
    }
    if (body['card'] is! Map<String, dynamic>) {
      throw const FormatException('Resposta de cartão Mercado Pago inválida');
    }
    return body['card'] as Map<String, dynamic>;
  }

  Future<void> removeMercadoPagoCard(String cardId) async {
    final requestId = const Uuid().v4();
    AppLogger.info(
      'MercadoPagoCard',
      '→ DELETE cards/{id} | ID omitido | referência=$requestId',
    );
    final response = await _client
        .delete(
          Uri.parse(
            '${ApiConfig.baseUrl}/payments/mercadopago/cards/${Uri.encodeComponent(cardId)}',
          ),
          headers: {..._headers, 'X-Request-Id': requestId},
        )
        .timeout(requestTimeout);
    AppLogger.info(
      'MercadoPagoCard',
      '← DELETE cards/{id} | HTTP ${response.statusCode} | referência=$requestId',
    );
    if (response.statusCode != 204) {
      final decoded = jsonDecode(response.body);
      final body = decoded is Map<String, dynamic>
          ? decoded
          : <String, dynamic>{};
      throw _mercadoPagoCardRequestException(
        response,
        body,
        operation: 'card_remove',
        requestId: requestId,
      );
    }
  }

  MercadoPagoCardRequestException _mercadoPagoCardRequestException(
    http.Response response,
    Map<String, dynamic> body, {
    required String operation,
    required String requestId,
  }) {
    final rawDiagnostics = body['diagnostics'];
    final diagnostics = rawDiagnostics is Map<String, dynamic>
        ? rawDiagnostics
        : const <String, dynamic>{};
    final error = body['error'];
    final safeMessage = error is String
        ? error
        : 'Não foi possível concluir a operação do cartão Mercado Pago';
    final exception = MercadoPagoCardRequestException(
      operation: diagnostics['operation'] is String
          ? diagnostics['operation'] as String
          : operation,
      statusCode: diagnostics['upstreamStatus'] is int
          ? diagnostics['upstreamStatus'] as int
          : response.statusCode,
      requestId: diagnostics['requestId'] is String
          ? diagnostics['requestId'] as String
          : requestId,
      upstreamRequestId: diagnostics['upstreamRequestId'] is String
          ? diagnostics['upstreamRequestId'] as String
          : null,
      upstreamCode: diagnostics['upstreamCode'] is String
          ? diagnostics['upstreamCode'] as String
          : null,
      upstreamMessage: diagnostics['upstreamMessage'] is String
          ? diagnostics['upstreamMessage'] as String
          : null,
      sandboxCustomerEmail: diagnostics['sandboxCustomerEmail'] is String
          ? diagnostics['sandboxCustomerEmail'] as String
          : null,
      upstreamResponse: diagnostics['upstreamResponse'] is String
          ? diagnostics['upstreamResponse'] as String
          : null,
      upstreamRequest: diagnostics['upstreamRequest'] is Map<String, dynamic>
          ? diagnostics['upstreamRequest'] as Map<String, dynamic>
          : null,
      message: safeMessage,
    );
    AppLogger.error(
      'MercadoPagoCard',
      'Falha na API | ${exception.toString()}',
    );
    return exception;
  }

  Future<Map<String, dynamic>> getPagBankCheckoutConfig() async {
    final response = await _client
        .get(
          Uri.parse('${ApiConfig.baseUrl}/payments/pagbank/checkout-config'),
          headers: _headers,
        )
        .timeout(requestTimeout);
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível verificar o PagBank');
    }
    return body;
  }

  Future<List<Map<String, dynamic>>> getPagBankSavedCards() async {
    final response = await _client
        .get(
          Uri.parse('${ApiConfig.baseUrl}/payments/pagbank/cards'),
          headers: _headers,
        )
        .timeout(requestTimeout);
    final decoded = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = decoded is Map<String, dynamic> ? decoded : {};
      throw Exception(body['error'] ?? 'Não foi possível carregar os cartões');
    }
    if (decoded is! Map<String, dynamic> || decoded['cards'] is! List) {
      throw const FormatException('Resposta de cartões PagBank inválida');
    }
    return (decoded['cards'] as List)
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  Future<Map<String, dynamic>> getPagBankCardPublicKey() async {
    final response = await _client
        .get(
          Uri.parse('${ApiConfig.baseUrl}/payments/pagbank/cards/public-key'),
          headers: _headers,
        )
        .timeout(requestTimeout);
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível carregar a chave');
    }
    if (body['publicKey'] is! String || (body['publicKey'] as String).isEmpty) {
      throw const FormatException('Chave pública PagBank inválida');
    }
    return body;
  }

  Future<Map<String, dynamic>> savePagBankCard({
    required String encryptedCard,
    required String holderName,
    required String taxId,
  }) async {
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}/payments/pagbank/cards'),
          headers: _headers,
          body: jsonEncode({
            'encryptedCard': encryptedCard,
            'holderName': holderName,
            'taxId': taxId,
            'consent': true,
          }),
        )
        .timeout(requestTimeout);
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível salvar o cartão');
    }
    if (body['card'] is! Map<String, dynamic>) {
      throw const FormatException('Resposta de cartão PagBank inválida');
    }
    return body['card'] as Map<String, dynamic>;
  }

  Future<void> removePagBankCard(String cardId) async {
    final response = await _client
        .delete(
          Uri.parse('${ApiConfig.baseUrl}/payments/pagbank/cards/$cardId'),
          headers: _headers,
        )
        .timeout(requestTimeout);
    if (response.statusCode != 204) {
      final decoded = jsonDecode(response.body);
      final body = decoded is Map<String, dynamic> ? decoded : {};
      throw Exception(body['error'] ?? 'Não foi possível remover o cartão');
    }
  }

  Future<Map<String, dynamic>> payRideWithPagBank({
    required String serviceId,
    required String method,
    String? savedCardId,
    String? securityCode,
  }) async {
    if (!const {'PIX', 'CARD'}.contains(method)) {
      throw ArgumentError.value(
        method,
        'method',
        'Forma de pagamento inválida',
      );
    }
    final idempotencyCacheKey = '$serviceId:$method';
    final idempotencyKey = _pagBankIdempotencyKeys.putIfAbsent(
      idempotencyCacheKey,
      () => const Uuid().v4(),
    );
    final response = await _client
        .post(
          Uri.parse(
            '${ApiConfig.baseUrl}/payments/pagbank/rides/$serviceId/payments',
          ),
          headers: {..._headers, 'Idempotency-Key': idempotencyKey},
          body: jsonEncode({
            'method': method,
            'savedCardId': ?savedCardId,
            if (securityCode case final value? when value.isNotEmpty)
              'securityCode': value,
          }),
        )
        .timeout(requestTimeout);
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível iniciar o pagamento');
    }
    if (body['paymentStatus'] == 'FAILED') {
      _pagBankIdempotencyKeys.remove(idempotencyCacheKey);
    }
    return body;
  }

  Future<Map<String, dynamic>> getPagBankRidePaymentStatus(
    String serviceId,
  ) async {
    final response = await _client
        .get(
          Uri.parse(
            '${ApiConfig.baseUrl}/payments/pagbank/rides/$serviceId/payments/latest',
          ),
          headers: _headers,
        )
        .timeout(requestTimeout);
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível consultar o pagamento',
      );
    }
    if (const {'PAID', 'FAILED'}.contains(body['paymentStatus'])) {
      _pagBankIdempotencyKeys.remove('$serviceId:PIX');
      _pagBankIdempotencyKeys.remove('$serviceId:CARD');
    }
    return body;
  }

  Future<Map<String, dynamic>> _mercadoPagoRidePaymentRequest(
    String method,
    String path,
    String serviceId,
  ) async {
    final response = await _client
        .send(
          http.Request(method, Uri.parse('${ApiConfig.baseUrl}$path'))
            ..headers.addAll({
              ..._headers,
              'Idempotency-Key': 'ride-payment:$serviceId',
            }),
        )
        .timeout(requestTimeout);
    final streamed = await http.Response.fromStream(response);
    final decoded = jsonDecode(streamed.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível iniciar o pagamento Mercado Pago',
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> createMercadoPagoPix(String serviceId) =>
      _mercadoPagoRidePaymentRequest(
        'POST',
        '/payments/mercadopago/rides/$serviceId/pix',
        serviceId,
      );

  Future<Map<String, dynamic>> createMercadoPagoPixPrepayment({
    required String category,
    required String originAddress,
    required double originLat,
    required double originLng,
    required String destAddress,
    required double destLat,
    required double destLng,
    required String idempotencyKey,
  }) async {
    final response = await _client.post(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/mercadopago/rides/pix-prepayments',
      ),
      headers: {..._headers, 'Idempotency-Key': idempotencyKey},
      body: jsonEncode({
        'category': category,
        'originAddress': originAddress,
        'originLat': originLat,
        'originLng': originLng,
        'destAddress': destAddress,
        'destLat': destLat,
        'destLng': destLng,
      }),
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível gerar o Pix da corrida',
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> refreshMercadoPagoPixPrepaymentStatus(
    String prepaymentId,
  ) async {
    final response = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/mercadopago/rides/pix-prepayments/$prepaymentId/status',
      ),
      headers: _headers,
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível verificar o pagamento Pix',
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> createMercadoPagoPointOrder(String serviceId) =>
      _mercadoPagoRidePaymentRequest(
        'POST',
        '/payments/mercadopago/rides/$serviceId/point-order',
        serviceId,
      );

  Future<Map<String, dynamic>> getMercadoPagoRideCardConfig(
    String serviceId,
  ) async {
    final response = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/mercadopago/rides/$serviceId/card-config',
      ),
      headers: _headers,
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível carregar o pagamento com cartão',
      );
    }
    if (body['publicKey'] is! String || (body['publicKey'] as String).isEmpty) {
      throw const FormatException('Chave pública Mercado Pago inválida');
    }
    return body;
  }

  Future<Map<String, dynamic>> payRideWithMercadoPagoCard({
    required String serviceId,
    required Map<String, dynamic> tokenizedCard,
  }) async {
    final response = await _client.post(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/mercadopago/rides/$serviceId/card',
      ),
      headers: {
        ..._headers,
        'Idempotency-Key': 'mp-card:$serviceId:${const Uuid().v4()}',
      },
      body: jsonEncode(tokenizedCard),
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível pagar a corrida com cartão',
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> refreshMercadoPagoPaymentStatus(
    String serviceId,
  ) async {
    final response = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/mercadopago/rides/$serviceId/status',
      ),
      headers: _headers,
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível consultar o pagamento Mercado Pago',
      );
    }
    return body;
  }

  Future<List<Map<String, dynamic>>> getSavedCards() async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/payments/cards'),
      headers: _headers,
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível carregar os cartões');
    }
    final cards = body['cards'];
    if (cards is! List) return const [];
    return cards
        .whereType<Map>()
        .map((card) => Map<String, dynamic>.from(card))
        .toList(growable: false);
  }

  Future<String> createStripeSetupIntent({required bool consent}) async {
    final response = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/payments/cards/setup-intent'),
      headers: {
        ..._headers,
        'Idempotency-Key':
            'card-setup:${DateTime.now().microsecondsSinceEpoch}',
      },
      body: jsonEncode({'consent': consent}),
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível preparar o cadastro do cartão',
      );
    }
    final secret = body['setupIntentClientSecret'];
    if (secret is! String || secret.isEmpty) {
      throw Exception('O Stripe não retornou a sessão segura do cartão');
    }
    return secret;
  }

  Future<void> setDefaultStripeCard(String paymentMethodId) async {
    final response = await _client.post(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/cards/${Uri.encodeComponent(paymentMethodId)}/default',
      ),
      headers: _headers,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      throw Exception(body['error'] ?? 'Não foi possível selecionar o cartão');
    }
  }

  Future<void> removeStripeCard(String paymentMethodId) async {
    final response = await _client.delete(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/cards/${Uri.encodeComponent(paymentMethodId)}',
      ),
      headers: _headers,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      throw Exception(body['error'] ?? 'Não foi possível remover o cartão');
    }
  }

  Future<void> presentStripePaymentSheet(String clientSecret) async {
    if (kIsWeb) {
      throw UnsupportedError(
        'O checkout do app Flutter está disponível no Android e iOS. Use a versão web para pagar no navegador.',
      );
    }
    Stripe.publishableKey = await getStripePublishableKey();
    Stripe.urlScheme = 'flowai';
    await Stripe.instance.applySettings();
    await Stripe.instance.initPaymentSheet(
      paymentSheetParameters: SetupPaymentSheetParameters(
        paymentIntentClientSecret: clientSecret,
        merchantDisplayName: 'Flowai',
        returnURL: 'flowai://stripe-redirect',
      ),
    );
    await Stripe.instance.presentPaymentSheet();
  }

  Future<void> presentStripeSetupSheet(String clientSecret) async {
    if (kIsWeb) {
      throw UnsupportedError(
        'O cadastro seguro de cartão é feito pelo app Android/iOS. Use a versão web para o checkout.',
      );
    }
    Stripe.publishableKey = await getStripePublishableKey();
    Stripe.urlScheme = 'flowai';
    await Stripe.instance.applySettings();
    await Stripe.instance.initPaymentSheet(
      paymentSheetParameters: SetupPaymentSheetParameters(
        setupIntentClientSecret: clientSecret,
        merchantDisplayName: 'VeloDireto',
        returnURL: 'flowai://stripe-redirect',
      ),
    );
    await Stripe.instance.presentPaymentSheet();
  }
}
