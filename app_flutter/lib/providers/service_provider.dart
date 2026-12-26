import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_stripe/flutter_stripe.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';
import '../models/service_model.dart';
import '../services/active_service_storage.dart';
import '../utils/app_logger.dart';
import '../utils/service_status.dart';

class ServiceNotFoundException implements Exception {
  final String serviceId;

  const ServiceNotFoundException(this.serviceId);

  @override
  String toString() => 'A corrida não foi encontrada.';
}

class RideQuoteExpiredException implements Exception {
  const RideQuoteExpiredException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PendingRideDebtException implements Exception {
  const PendingRideDebtException(this.message, this.amountCents);

  final String message;
  final int? amountCents;

  @override
  String toString() => message;
}

class RideCreationApiException implements Exception {
  const RideCreationApiException({
    required this.statusCode,
    required this.message,
    this.code,
  });

  final int statusCode;
  final String message;
  final String? code;

  bool get outcomeMayBeUnknown =>
      statusCode >= 500 || code == 'CARD_PREAUTHORIZATION_IN_PROGRESS';

  @override
  String toString() => message;
}

class ActiveServiceRestoreException implements Exception {
  const ActiveServiceRestoreException();

  @override
  String toString() => 'Não foi possível confirmar o estado da viagem salva.';
}

int? _jsonInt(dynamic value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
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
  final Map<String, DateTime> _realtimePaymentUpdatedAt = {};
  Future<Map<String, dynamic>>? _pricingConfigFuture;
  DateTime? _pricingConfigCachedAt;

  ServiceProvider(
    this._tokenProvider, {
    this._userIdProvider,
    ServiceRequest? initialRequest,
    http.Client? client,
    this.requestTimeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client(),
       _sessionUserId = _userIdProvider?.call(),
       _currentRequest = initialRequest;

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
    _realtimePaymentUpdatedAt.clear();
    _pricingConfigFuture = null;
    _pricingConfigCachedAt = null;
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
    if (request == null) throw const ActiveServiceRestoreException();
    if (!_isActive(request.status)) {
      await _clearPersistedActiveService(userId: userId);
      if (_currentRequest?.id == request.id) {
        _currentRequest = null;
        notifyListeners();
      }
      return null;
    }
    return request;
  }

  bool _isActive(String status) => isActiveServiceStatus(status);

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
    required String fareQuoteToken,
    String? idempotencyKey,
    String pointTender = 'PIX',
    bool quietRide = false,
    bool extraLuggage = false,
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
        if (paymentMethod == 'MERCADOPAGO_POINT') 'pointTender': pointTender,
        'fareQuoteToken': fareQuoteToken,
        'quietRide': quietRide,
        'extraLuggage': extraLuggage,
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
        final code = errorBody['code'];
        if (code == 'RIDE_QUOTE_EXPIRED_OR_INVALID' ||
            code == 'RIDE_CANCELLATION_POLICY_CHANGED' ||
            code == 'PENDING_RIDE_BALANCE_CHANGED') {
          throw RideQuoteExpiredException(err.toString());
        }
        if (code == 'PENDING_RIDE_DEBT') {
          throw PendingRideDebtException(
            err.toString(),
            _jsonInt(errorBody['amountCents']),
          );
        }
        log(
          'SERVICE: Create FAILED - $err',
          name: 'ServiceProvider',
          error: err,
        );
        throw RideCreationApiException(
          statusCode: resp.statusCode,
          message: err.toString(),
          code: code is String ? code : null,
        );
      }

      final responseBody = jsonDecode(resp.body) as Map<String, dynamic>;
      final request = ServiceRequest.fromJson(responseBody);
      final existingIndex = _requests.indexWhere(
        (existing) => existing.id == request.id,
      );
      if (existingIndex >= 0) {
        _requests[existingIndex] = request;
      } else {
        _requests.insert(0, request);
      }
      _currentRequest = request;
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

  Future<ServiceRequest> authorizeRidePayment(String serviceId) async {
    final generation = _sessionGeneration;
    final requestUserId = _userIdProvider?.call();
    final response = await _client
        .post(
          Uri.parse(
            '${ApiConfig.baseUrl}/services/$serviceId/payment-authorization',
          ),
          headers: _headers,
        )
        .timeout(requestTimeout);
    if (generation != _sessionGeneration) {
      throw StateError('A sessão mudou durante a autorização do pagamento');
    }

    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível confirmar a autorização do cartão',
      );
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

  Future<ServiceRequest> changeRidePaymentMethod(
    String serviceId,
    String method,
  ) async {
    if (method != 'CASH') {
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

  Future<bool> retryRideDispatch(String serviceId) async {
    final generation = _sessionGeneration;
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/redispatch'),
          headers: _headers,
          body: jsonEncode(const <String, dynamic>{}),
        )
        .timeout(requestTimeout);
    if (generation != _sessionGeneration) {
      throw StateError('A sessão mudou durante a nova busca por motorista');
    }

    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode != 202) {
      throw Exception(
        body['error'] ?? 'Não foi possível buscar outro motorista',
      );
    }

    final updated = await refreshService(serviceId);
    if (updated == null) {
      throw Exception(
        'A nova busca foi iniciada, mas não foi possível atualizar a corrida',
      );
    }
    return body['dispatchQueued'] == true;
  }

  Future<Map<String, dynamic>> quoteService({
    required String category,
    required String originAddress,
    required double originLat,
    required double originLng,
    required String destAddress,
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
            'originAddress': originAddress,
            'originLat': originLat,
            'originLng': originLng,
            'destAddress': destAddress,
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
      final code = body['code'];
      final error = body['error'];
      if (code == 'PENDING_RIDE_DEBT') {
        throw PendingRideDebtException(
          error is String ? error : 'Há uma taxa de viagem pendente.',
          _jsonInt(body['amountCents']),
        );
      }
      if (code == 'RIDE_QUOTE_EXPIRED_OR_INVALID' ||
          code == 'RIDE_CANCELLATION_POLICY_CHANGED' ||
          code == 'PENDING_RIDE_BALANCE_CHANGED') {
        throw RideQuoteExpiredException(
          error is String ? error : 'A cotação precisa ser atualizada.',
        );
      }
      final details = [
        if (code is String && code.isNotEmpty) code,
        if (error is String && error.isNotEmpty) error,
      ].join(': ');
      throw Exception(
        'HTTP ${response.statusCode}'
        '${details.isEmpty ? '' : ' - $details'}',
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> getRidePricingConfig() async {
    final cachedAt = _pricingConfigCachedAt;
    final cached = _pricingConfigFuture;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < const Duration(minutes: 5)) {
      return cached;
    }
    late final Future<Map<String, dynamic>> request;
    request = _loadRidePricingConfig().catchError((error) {
      if (identical(_pricingConfigFuture, request)) {
        _pricingConfigFuture = null;
        _pricingConfigCachedAt = null;
      }
      throw error;
    });
    _pricingConfigFuture = request;
    _pricingConfigCachedAt = DateTime.now();
    return request;
  }

  Future<Map<String, dynamic>> _loadRidePricingConfig() async {
    final response = await _client
        .get(
          Uri.parse('${ApiConfig.baseUrl}/services/pricing-config'),
          headers: _headers,
        )
        .timeout(requestTimeout);
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível carregar a configuração de preços',
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> getRideDebts() async {
    final response = await _client
        .get(Uri.parse('${ApiConfig.baseUrl}/ride-debts/me'), headers: _headers)
        .timeout(requestTimeout);
    return _rideDebtResponseBody(
      response,
      fallbackError: 'Não foi possível consultar as taxas pendentes.',
    );
  }

  Future<Map<String, dynamic>> createRideDebtPixPayment({
    String? creditorProviderId,
    int? amountCents,
    required String idempotencyKey,
  }) async {
    final requestBody = <String, dynamic>{};
    if (creditorProviderId != null) {
      requestBody['creditorProviderId'] = creditorProviderId;
    }
    if (amountCents != null) requestBody['amountCents'] = amountCents;
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}/ride-debts/payments'),
          headers: {
            ..._headers,
            'Idempotency-Key': idempotencyKey,
            'Content-Type': 'application/json',
          },
          body: jsonEncode(requestBody),
        )
        .timeout(requestTimeout);
    return _rideDebtResponseBody(
      response,
      fallbackError: 'Não foi possível gerar o Pix.',
      allowPaymentConflict: true,
    );
  }

  Future<Map<String, dynamic>> getRideDebtPayment(String paymentId) async {
    final response = await _client
        .get(
          Uri.parse(
            '${ApiConfig.baseUrl}/ride-debts/payments/'
            '${Uri.encodeComponent(paymentId)}',
          ),
          headers: _headers,
        )
        .timeout(requestTimeout);
    return _rideDebtResponseBody(
      response,
      fallbackError: 'Não foi possível consultar o pagamento Pix.',
    );
  }

  Map<String, dynamic> _rideDebtResponseBody(
    http.Response response, {
    required String fallbackError,
    bool allowPaymentConflict = false,
  }) {
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    final isRecoverablePaymentConflict =
        allowPaymentConflict &&
        response.statusCode == 409 &&
        body['payment'] is Map;
    if ((response.statusCode < 200 || response.statusCode >= 300) &&
        !isRecoverablePaymentConflict) {
      throw Exception(body['error'] ?? fallbackError);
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

  Future<ServiceRequest> addRideStop({
    required String serviceId,
    required String address,
    required double lat,
    required double lng,
  }) async {
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/stops'),
          headers: _headers,
          body: jsonEncode({
            'destAddress': address,
            'destLat': lat,
            'destLng': lng,
          }),
        )
        .timeout(requestTimeout);
    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode != 201) {
      throw Exception(body['error'] ?? 'Não foi possível adicionar a parada.');
    }
    final updated = ServiceRequest.fromJson(body);
    final index = _requests.indexWhere((request) => request.id == serviceId);
    if (index >= 0) _requests[index] = updated;
    if (_currentRequest?.id == serviceId) _currentRequest = updated;
    notifyListeners();
    return updated;
  }

  void updateDriverLocationLocally(
    String serviceId,
    double lat,
    double lng, {
    double? heading,
    double? speedKmh,
    DateTime? locationUpdatedAt,
  }) {
    final index = _requests.indexWhere((request) => request.id == serviceId);
    final request = index >= 0
        ? _requests[index]
        : _currentRequest?.id == serviceId
        ? _currentRequest
        : null;
    final driver = request?.assignedDriver;
    if (request == null || driver == null) return;
    if (locationUpdatedAt != null &&
        driver.locationUpdatedAt != null &&
        !locationUpdatedAt.isAfter(driver.locationUpdatedAt!)) {
      return;
    }

    final updated = request.copyWith(
      assignedDriver: driver.copyWith(
        lat: lat,
        lng: lng,
        heading: heading,
        speedKmh: speedKmh,
        locationUpdatedAt: locationUpdatedAt,
      ),
    );
    if (index >= 0) _requests[index] = updated;
    if (_currentRequest?.id == serviceId) _currentRequest = updated;
    notifyListeners();
  }

  void updateRideStatusLocally(String serviceId, String status) {
    final index = _requests.indexWhere((request) => request.id == serviceId);
    final current = index >= 0
        ? _requests[index]
        : _currentRequest?.id == serviceId
        ? _currentRequest
        : null;
    if (current == null || current.status == status) return;

    final updated = current.copyWith(status: status);
    if (index >= 0) {
      _requests[index] = updated;
    } else {
      _requests.insert(0, updated);
    }
    if (_currentRequest?.id == serviceId) {
      _currentRequest = updated;
    }
    notifyListeners();
  }

  void updateRidePaymentLocally({
    required String serviceId,
    required String paymentMethod,
    String? pointTender,
    String? paymentStatus,
    DateTime? updatedAt,
  }) {
    if (!const {
      'CASH',
      'MERCADOPAGO_POINT',
      'MERCADOPAGO_CARD',
    }.contains(paymentMethod)) {
      return;
    }

    final index = _requests.indexWhere((request) => request.id == serviceId);
    final current = index >= 0
        ? _requests[index]
        : _currentRequest?.id == serviceId
        ? _currentRequest
        : null;
    if (current == null) return;
    final previousUpdatedAt = _realtimePaymentUpdatedAt[serviceId];
    if (updatedAt != null &&
        previousUpdatedAt != null &&
        updatedAt.isBefore(previousUpdatedAt)) {
      return;
    }

    final updated = current.copyWith(
      paymentMethod: paymentMethod,
      pointTender: pointTender ?? current.pointTender,
      paymentStatus: paymentStatus ?? current.paymentStatus,
    );
    if (updatedAt != null) _realtimePaymentUpdatedAt[serviceId] = updatedAt;
    if (index >= 0) {
      _requests[index] = updated;
    } else {
      _requests.insert(0, updated);
    }
    if (_currentRequest?.id == serviceId) _currentRequest = updated;
    notifyListeners();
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

  Future<ServiceRequest> decideRideCancellationProposal({
    required String serviceId,
    required String proposalId,
    required bool accept,
  }) {
    return _postRideCancellationAction(
      '/services/${Uri.encodeComponent(serviceId)}/cancellation-proposals/'
      '${Uri.encodeComponent(proposalId)}/decision',
      {'decision': accept ? 'ACCEPT' : 'DECLINE'},
    );
  }

  Future<ServiceRequest> requestEarlyDropoff(String serviceId) {
    return _postRideCancellationAction(
      '/services/${Uri.encodeComponent(serviceId)}/early-dropoff-proposals',
      const <String, dynamic>{},
    );
  }

  Future<ServiceRequest> confirmRideCancellationFarePayment({
    required String serviceId,
    required String proposalId,
  }) {
    return _postRideCancellationAction(
      '/services/${Uri.encodeComponent(serviceId)}/cancellation-proposals/'
      '${Uri.encodeComponent(proposalId)}/confirm-fare-payment',
      const <String, dynamic>{},
    );
  }

  Future<ServiceRequest> confirmRideCancellationCashReceipt({
    required String serviceId,
    required String proposalId,
  }) {
    return _postRideCancellationAction(
      '/services/${Uri.encodeComponent(serviceId)}/cancellation-proposals/'
      '${Uri.encodeComponent(proposalId)}/confirm-cash-receipt',
      const <String, dynamic>{},
    );
  }

  Future<ServiceRequest> _postRideCancellationAction(
    String endpoint,
    Map<String, dynamic> payload,
  ) async {
    final generation = _sessionGeneration;
    final requestUserId = _userIdProvider?.call();
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}$endpoint'),
          headers: _headers,
          body: jsonEncode(payload),
        )
        .timeout(requestTimeout);
    if (generation != _sessionGeneration) {
      throw StateError('A sessão mudou durante a confirmação do cancelamento');
    }

    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final details = [
        if (body['code'] is String && (body['code'] as String).isNotEmpty)
          body['code'],
        if (body['error'] is String && (body['error'] as String).isNotEmpty)
          body['error'],
      ].join(': ');
      throw Exception(
        'HTTP ${response.statusCode}'
        '${details.isEmpty ? '' : ' - $details'}',
      );
    }
    final updated = ServiceRequest.fromJson(body);
    final index = _requests.indexWhere((request) => request.id == updated.id);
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

  Future<ServiceRequest?> respondToPointCashFallback({
    required String serviceId,
    required bool accept,
  }) async {
    final generation = _sessionGeneration;
    final response = await _client
        .post(
          Uri.parse(
            '${ApiConfig.baseUrl}/payments/mercadopago-point/rides/'
            '${Uri.encodeComponent(serviceId)}/cash-fallback-response',
          ),
          headers: _headers,
          body: jsonEncode({'accept': accept}),
        )
        .timeout(requestTimeout);
    if (generation != _sessionGeneration) {
      throw StateError(
        'A sessão mudou durante a resposta à solicitação de pagamento',
      );
    }

    final decoded = jsonDecode(response.body);
    final body = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = body['code'];
      final error = body['error'];
      final details = [
        if (code is String && code.isNotEmpty) code,
        if (error is String && error.isNotEmpty) error,
      ].join(': ');
      throw Exception(
        'HTTP ${response.statusCode}'
        '${details.isEmpty ? '' : ' - $details'}',
      );
    }
    return refreshService(serviceId);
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
      AppLogger.warn(
        'ServiceProvider',
        'GET /services/$serviceId HTTP ${response.statusCode}',
      );
      if (response.statusCode == 404) {
        await _clearPersistedActiveService(userId: requestUserId);
        final hadCachedRequest = _requests.any(
          (request) => request.id == serviceId,
        );
        _requests.removeWhere((request) => request.id == serviceId);
        final hadCurrentRequest = _currentRequest?.id == serviceId;
        if (hadCurrentRequest) _currentRequest = null;
        _realtimePaymentUpdatedAt.remove(serviceId);
        if (hadCachedRequest || hadCurrentRequest) notifyListeners();
        throw ServiceNotFoundException(serviceId);
      }
      return null;
    }

    var updated = ServiceRequest.fromJson(jsonDecode(response.body));
    final previousRequest = _requests.firstWhere(
      (request) => request.id == serviceId,
      orElse: () =>
          _currentRequest?.id == serviceId ? _currentRequest! : updated,
    );
    final paymentEventUpdatedAt = _realtimePaymentUpdatedAt[serviceId];
    if (paymentEventUpdatedAt != null) {
      if (updated.updatedAt.isBefore(paymentEventUpdatedAt)) {
        updated = updated.copyWith(
          paymentMethod: previousRequest.paymentMethod,
          pointTender: previousRequest.pointTender,
          paymentStatus: previousRequest.paymentStatus,
        );
      } else {
        _realtimePaymentUpdatedAt.remove(serviceId);
      }
    }
    final previousDriver = previousRequest.assignedDriver;
    final updatedDriver = updated.assignedDriver;
    if (previousDriver?.locationUpdatedAt != null &&
        updatedDriver != null &&
        (updatedDriver.locationUpdatedAt == null ||
            updatedDriver.locationUpdatedAt!.isBefore(
              previousDriver!.locationUpdatedAt!,
            ))) {
      updated = updated.copyWith(assignedDriver: previousDriver);
    }
    final currentDriver = updated.assignedDriver;
    final currentAvatarUrl = currentDriver?.avatarUrl;
    if (currentDriver != null &&
        (currentAvatarUrl == null || currentAvatarUrl.trim().isEmpty)) {
      final previousAvatarUrl = previousDriver?.id == currentDriver.id
          ? previousDriver?.avatarUrl
          : null;
      final notifiedAvatarUrl = previousRequest.notifiedDrivers
          .where((driver) => driver.id == currentDriver.id)
          .map((driver) => driver.avatarUrl)
          .firstWhere(
            (url) => url?.trim().isNotEmpty == true,
            orElse: () => null,
          );
      final avatarUrl = previousAvatarUrl ?? notifiedAvatarUrl;
      if (avatarUrl != null && avatarUrl.trim().isNotEmpty) {
        updated = updated.copyWith(
          assignedDriver: currentDriver.copyWith(avatarUrl: avatarUrl),
        );
      }
    }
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
    String? purpose,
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
        body: jsonEncode({'purpose': ?purpose}),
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

  Future<bool> getStripeOffSessionConsent() async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/payments/cards/off-session-consent'),
      headers: _headers,
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível consultar a autorização de cobrança',
      );
    }
    final enabled = body['enabled'];
    if (enabled is! bool) {
      throw Exception('O servidor retornou uma autorização inválida');
    }
    return enabled;
  }

  Future<void> setStripeOffSessionConsent({required bool enabled}) async {
    final response = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/payments/cards/off-session-consent'),
      headers: _headers,
      body: jsonEncode({'enabled': enabled}),
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['error'] ?? 'Não foi possível atualizar a autorização de cobrança',
      );
    }
    if (body['enabled'] != enabled) {
      throw Exception('O servidor não confirmou a autorização de cobrança');
    }
  }

  Future<String> createStripeSetupIntent() async {
    final response = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/payments/cards/setup-intent'),
      headers: {
        ..._headers,
        'Idempotency-Key':
            'card-setup:${DateTime.now().microsecondsSinceEpoch}',
      },
      body: jsonEncode({}),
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
        merchantDisplayName: 'Killpy',
        returnURL: 'flowai://stripe-redirect',
      ),
    );
    await Stripe.instance.presentPaymentSheet();
  }
}
