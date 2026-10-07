import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'package:http/http.dart' as http;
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

    final request = await refreshService(serviceId);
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
    String? cardToken,
    String? paymentMethodId,
    String? paymentMethodType,
    String? identificationNumber,
    String? idempotencyKey,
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
        if (cardToken != null && cardToken.isNotEmpty) 'cardToken': cardToken,
        if (paymentMethodId != null && paymentMethodId.isNotEmpty)
          'paymentMethodId': paymentMethodId,
        if (paymentMethodType != null && paymentMethodType.isNotEmpty)
          'paymentMethodType': paymentMethodType,
        if (cardToken != null &&
            cardToken.isNotEmpty &&
            identificationNumber != null &&
            identificationNumber.isNotEmpty)
          'identificationNumber': identificationNumber,
        if (cardToken != null && cardToken.isNotEmpty) 'installments': 1,
      };
      final resp = await _client
          .post(
            Uri.parse('${ApiConfig.baseUrl}/services'),
            headers: {
              ..._headers,
              if (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
                'Idempotency-Key': idempotencyKey.trim(),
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

      final request = ServiceRequest.fromJson(jsonDecode(resp.body));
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
    if (!const {'PIX', 'DIRECT'}.contains(method)) {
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
    String? cardToken,
    String? paymentMethodId,
    String? paymentMethodType,
    String? identificationNumber,
    int? installments,
    String? idempotencyKey,
    String? requestId,
  }) async {
    final payload = <String, dynamic>{};
    if (cardToken != null && cardToken.isNotEmpty) {
      payload['cardToken'] = cardToken;
    }
    if (paymentMethodId != null && paymentMethodId.isNotEmpty) {
      payload['paymentMethodId'] = paymentMethodId;
    }
    if (paymentMethodType != null && paymentMethodType.isNotEmpty) {
      payload['paymentMethodType'] = paymentMethodType;
    }
    if (identificationNumber != null && identificationNumber.isNotEmpty) {
      payload['identificationNumber'] = identificationNumber;
    }
    if (installments != null) {
      payload['installments'] = installments;
    }

    final stopwatch = Stopwatch()..start();
    AppLogger.info(
      'PaymentCheckout',
      '→ POST /payments/checkout/$serviceId requestId=${requestId ?? 'none'}, paymentMethodId=${paymentMethodId ?? 'none'}, paymentMethodType=${paymentMethodType ?? 'none'}, installments=${installments ?? 1}',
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
        body: jsonEncode(payload),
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

  Future<bool> getMercadoPagoSandboxAvailability() async {
    final response = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/mercadopago/sandbox/availability',
      ),
      headers: _headers,
    );
    final decoded = jsonDecode(response.body);
    if (response.statusCode != 200 || decoded is! Map<String, dynamic>) {
      throw Exception(
        decoded is Map<String, dynamic>
            ? decoded['error'] ??
                  'Não foi possível verificar o pagamento de teste'
            : 'Não foi possível verificar o pagamento de teste',
      );
    }
    return decoded['available'] == true;
  }

  Future<Map<String, dynamic>> getMercadoPagoSandboxRideCards(
    String serviceId,
  ) async {
    final response = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/mercadopago/sandbox/ride/$serviceId/cards',
      ),
      headers: _headers,
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível carregar os cartões de teste',
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> saveMercadoPagoSandboxRideCard(
    String serviceId, {
    required String token,
    required String paymentMethodId,
    required String idempotencyKey,
  }) async {
    final response = await _client.post(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/mercadopago/sandbox/ride/$serviceId/cards',
      ),
      headers: {..._headers, 'Idempotency-Key': idempotencyKey},
      body: jsonEncode({'token': token, 'paymentMethodId': paymentMethodId}),
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível salvar o cartão de teste',
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> createMercadoPagoSandboxRidePayment(
    String serviceId, {
    required String method,
    required String idempotencyKey,
    String? cardId,
    String? cardToken,
    String? paymentMethodId,
    String? identificationNumber,
  }) async {
    final response = await _client.post(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/mercadopago/sandbox/ride/$serviceId/payment',
      ),
      headers: {..._headers, 'Idempotency-Key': idempotencyKey},
      body: jsonEncode({
        'method': method,
        'cardId': ?cardId,
        'cardToken': ?cardToken,
        'paymentMethodId': ?paymentMethodId,
        'identificationNumber': ?identificationNumber,
      }),
    );
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível pagar a corrida');
    }
    return body;
  }

  Future<String> getMercadoPagoPublicKey() async {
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
    final publicKey = body['publicKey'];
    if (publicKey is! String || publicKey.isEmpty) {
      throw Exception('Pagamento com cartão não está configurado');
    }
    return publicKey;
  }

  Future<List<Map<String, dynamic>>> getSavedPaymentCards() async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/payments/cards'),
      headers: _headers,
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível consultar cartões');
    }
    return (body['cards'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> getPaymentCheckoutConfig(
    String serviceId,
  ) async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/payments/checkout/$serviceId/config'),
      headers: _headers,
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível carregar o cartão salvo',
      );
    }
    return body;
  }

  Future<void> deleteSavedPaymentCard(String cardId) async {
    final response = await _client.delete(
      Uri.parse(
        '${ApiConfig.baseUrl}/payments/cards/${Uri.encodeComponent(cardId)}',
      ),
      headers: _headers,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      throw Exception(body['error'] ?? 'Não foi possível remover o cartão');
    }
  }

  Future<Map<String, dynamic>> saveTokenizedPaymentCard(
    String token, {
    required String requestId,
  }) async {
    final response = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/payments/cards'),
      headers: {..._headers, 'X-Request-Id': requestId},
      body: jsonEncode({'token': token}),
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível salvar o cartão');
    }
    return body['card'] as Map<String, dynamic>;
  }

  Future<void> refreshPayment(String serviceId) async {
    await refreshService(serviceId);
  }
}
