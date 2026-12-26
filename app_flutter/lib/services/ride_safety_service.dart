import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';

class RideSafetyService {
  factory RideSafetyService({String? token, http.Client? client}) =>
      RideSafetyService._(token, client);

  RideSafetyService._(this._token, http.Client? client)
    : _client = client ?? http.Client();

  final String? _token;
  final http.Client _client;

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if ((_token ?? '').isNotEmpty) 'Authorization': 'Bearer $_token',
  };

  Future<List<Map<String, dynamic>>> loadTrustedContacts() async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/users/me/trusted-contacts'),
      headers: _headers,
    );
    final body = _decode(response.body);
    if (response.statusCode != 200 || body is! List) {
      throw Exception(_error(body, 'Não foi possível carregar os contatos.'));
    }
    return body.whereType<Map>().map(Map<String, dynamic>.from).toList();
  }

  Future<void> addTrustedContact({
    required String name,
    required String phone,
  }) async {
    final response = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/users/me/trusted-contacts'),
      headers: _headers,
      body: jsonEncode({'name': name, 'phone': phone}),
    );
    final body = _decode(response.body);
    if (response.statusCode != 201) {
      throw Exception(_error(body, 'Não foi possível salvar o contato.'));
    }
  }

  Future<void> deleteTrustedContact(String id) async {
    final response = await _client.delete(
      Uri.parse(
        '${ApiConfig.baseUrl}/users/me/trusted-contacts/${Uri.encodeComponent(id)}',
      ),
      headers: _headers,
    );
    if (response.statusCode != 204) {
      throw Exception(
        _error(_decode(response.body), 'Não foi possível remover o contato.'),
      );
    }
  }

  Future<String> createShareLink(String serviceId) async {
    final response = await _client.post(
      Uri.parse(
        '${ApiConfig.baseUrl}/services/${Uri.encodeComponent(serviceId)}/share-link',
      ),
      headers: _headers,
    );
    final body = _decode(response.body);
    if (response.statusCode != 201 || body is! Map || body['url'] is! String) {
      throw Exception(
        _error(body, 'Não foi possível criar o link de acompanhamento.'),
      );
    }
    return body['url'] as String;
  }

  Future<void> revokeShareLink(String serviceId) async {
    final response = await _client.delete(
      Uri.parse(
        '${ApiConfig.baseUrl}/services/${Uri.encodeComponent(serviceId)}/share-link',
      ),
      headers: _headers,
    );
    if (response.statusCode != 204) {
      throw Exception(
        _error(
          _decode(response.body),
          'Não foi possível revogar o link de acompanhamento.',
        ),
      );
    }
  }

  Future<Map<String, dynamic>> sendSos(String serviceId) async {
    final response = await _client.post(
      Uri.parse(
        '${ApiConfig.baseUrl}/services/${Uri.encodeComponent(serviceId)}/sos',
      ),
      headers: _headers,
    );
    final body = _decode(response.body);
    if (response.statusCode != 202 || body is! Map) {
      throw Exception(_error(body, 'Não foi possível enviar o SOS.'));
    }
    return Map<String, dynamic>.from(body);
  }

  static Future<Map<String, dynamic>> loadPublicTracking(String token) async {
    if (!RegExp(r'^[a-f0-9]{64}$', caseSensitive: false).hasMatch(token)) {
      throw Exception('Link de acompanhamento inválido ou expirado.');
    }
    final response = await http
        .get(
          Uri.parse(
            '${ApiConfig.baseUrl}/public/track/${Uri.encodeComponent(token)}',
          ),
        )
        .timeout(const Duration(seconds: 10));
    final body = _decode(response.body);
    if (response.statusCode == 404) {
      throw Exception('Link de acompanhamento inválido ou expirado.');
    }
    if (response.statusCode != 200 || body is! Map) {
      throw Exception(
        _error(body, 'Não foi possível carregar o acompanhamento.'),
      );
    }
    return Map<String, dynamic>.from(body);
  }

  static dynamic _decode(String body) {
    if (body.isEmpty) return const <String, dynamic>{};
    try {
      return jsonDecode(body);
    } on FormatException {
      return const <String, dynamic>{};
    }
  }

  static String _error(dynamic body, String fallback) {
    if (body is Map && body['error'] is String) return body['error'] as String;
    return fallback;
  }
}
