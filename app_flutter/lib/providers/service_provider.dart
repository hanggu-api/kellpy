import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:developer';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';
import '../models/service_model.dart';

class ServiceProvider with ChangeNotifier {
  final String? Function()? _tokenProvider;
  final List<ServiceRequest> _requests = [];
  ServiceRequest? _currentRequest;
  bool _loading = false;
  String? _error;

  ServiceProvider(this._tokenProvider);

  List<ServiceRequest> get requests => _requests;
  ServiceRequest? get currentRequest => _currentRequest;
  bool get loading => _loading;
  String? get error => _error;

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
    double? suggestedPrice,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();

    log(
      'SERVICE: Creating service - title=$title, category=$category',
      name: 'ServiceProvider',
    );
    final sw = Stopwatch()..start();

    try {
      final resp = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/services'),
        headers: _headers,
        body: jsonEncode({
          'title': title,
          'category': category,
          'originAddress': originAddress,
          'originLat': originLat,
          'originLng': originLng,
          'destAddress': destAddress,
          'destLat': destLat,
          'destLng': destLng,
          'suggestedPrice': suggestedPrice,
        }),
      );

      sw.stop();
      log(
        'SERVICE: Create response - status=${resp.statusCode}, ${sw.elapsedMilliseconds}ms',
        name: 'ServiceProvider',
      );

      if (resp.statusCode != 201) {
        final err = jsonDecode(resp.body)['error'] ?? 'Erro ao solicitar';
        log(
          'SERVICE: Create FAILED - $err',
          name: 'ServiceProvider',
          error: err,
        );
        throw Exception(err);
      }

      final request = ServiceRequest.fromJson(jsonDecode(resp.body));
      _currentRequest = request;
      _requests.insert(0, request);
      log(
        'SERVICE: Created successfully - status=${request.status}',
        name: 'ServiceProvider',
      );
      notifyListeners();
      return request;
    } catch (e) {
      _error = e.toString();
      log('SERVICE: Exception - $e', name: 'ServiceProvider', error: e);
      rethrow;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> updateStatus(
    String serviceId,
    String status, {
    String? reason,
  }) async {
    log(
      'SERVICE: Updating status - id=$serviceId, status=$status',
      name: 'ServiceProvider',
    );

    final resp = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/status'),
      headers: _headers,
      body: jsonEncode({
        'status': status,
        ...?reason == null ? null : {'reason': reason},
      }),
    );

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
    _requests[_requests.indexWhere((r) => r.id == serviceId)] = updated;
    notifyListeners();
  }

  /// Recarrega uma corrida para refletir aceite e avanço do motorista.
  /// O simulador atualiza o banco diretamente, então o polling complementa
  /// o WebSocket sem exigir um segundo aparelho para testar o fluxo.
  Future<ServiceRequest?> refreshService(String serviceId) async {
    final response = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/services/$serviceId'),
      headers: _headers,
    );
    if (response.statusCode != 200) return null;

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
    return updated;
  }

  Future<void> submitReview(
    String serviceId,
    int rating,
    String? comment,
  ) async {
    log(
      'SERVICE: Submitting review - serviceId=$serviceId, rating=$rating',
      name: 'ServiceProvider',
    );

    final resp = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/review'),
      headers: _headers,
      body: jsonEncode({'rating': rating, 'comment': comment}),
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
}
