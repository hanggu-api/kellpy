import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../constants/api_config.dart';
import '../utils/app_logger.dart';
import 'live_location_session.dart';

class RideLocationSync {
  static const _queueLimit = 500;
  static const _batchLimit = 100;
  static const _uuid = Uuid();

  final String? Function() tokenProvider;
  final http.Client _client;
  final Map<String, Future<void>> _flushes = {};
  final LiveLocationSession _liveLocationSession = LiveLocationSession();

  RideLocationSync({required this.tokenProvider, http.Client? client})
    : _client = client ?? http.Client();

  static Future<void> clearForUser(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final prefixes = [
      'ride_location_outbox_CLIENT_${userId}_',
      'ride_location_outbox_PROVIDER_${userId}_',
    ];
    for (final key in prefs.getKeys()) {
      if (prefixes.any(key.startsWith)) await prefs.remove(key);
    }
  }

  Future<void> record({
    required String serviceId,
    required String userId,
    required String role,
    required double lat,
    required double lng,
    required DateTime capturedAt,
    double accuracyM = 100,
    double? speedMps,
    double? headingDeg,
  }) async {
    await enqueue(
      serviceId: serviceId,
      userId: userId,
      role: role,
      lat: lat,
      lng: lng,
      capturedAt: capturedAt,
      accuracyM: accuracyM,
      speedMps: speedMps,
      headingDeg: headingDeg,
    );
    await flush(serviceId: serviceId, userId: userId, role: role);
  }

  Future<void> enqueue({
    required String serviceId,
    required String userId,
    required String role,
    required double lat,
    required double lng,
    required DateTime capturedAt,
    double accuracyM = 100,
    double? speedMps,
    double? headingDeg,
  }) async {
    final key = _queueKey(serviceId, userId, role);
    final prefs = await SharedPreferences.getInstance();
    final pending = _readQueue(prefs.getString(key));
    pending.add({
      'id': _uuid.v4(),
      ..._liveLocationSession.createSample(
        lat: lat,
        lng: lng,
        capturedAt: capturedAt,
        accuracyM: accuracyM,
        speedMps: speedMps,
        headingDeg: headingDeg,
      ),
    });
    if (pending.length > _queueLimit) {
      pending.removeRange(0, pending.length - _queueLimit);
    }
    await prefs.setString(key, jsonEncode(pending));
  }

  Future<void> flush({
    required String serviceId,
    required String userId,
    required String role,
  }) async {
    final key = _queueKey(serviceId, userId, role);
    final active = _flushes[key];
    if (active != null) return active;
    final operation = _flushQueue(key, serviceId, role);
    _flushes[key] = operation;
    try {
      await operation;
    } finally {
      if (identical(_flushes[key], operation)) _flushes.remove(key);
    }
  }

  Future<void> _flushQueue(String key, String serviceId, String role) async {
    final token = tokenProvider();
    if (token == null || token.isEmpty) {
      AppLogger.warn(
        'RideLocationSync',
        'Lote GPS não enviado: sessão sem token (role=$role)',
      );
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    while (true) {
      final pending = _readQueue(prefs.getString(key));
      if (pending.isEmpty) {
        await prefs.remove(key);
        return;
      }
      final batch = pending.take(_batchLimit).toList(growable: false);
      http.Response response;
      try {
        AppLogger.debug(
          'RideLocationSync',
          'Enviando lote GPS role=$role pontos=${batch.length} '
              'capturedAt=${batch.first['capturedAt']}..${batch.last['capturedAt']}',
        );
        response = await _client
            .post(
              Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/locations'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode({'points': batch}),
            )
            .timeout(const Duration(seconds: 8));
      } catch (error) {
        AppLogger.warn(
          'RideLocationSync',
          'Falha ao enviar lote GPS role=$role (${error.runtimeType})',
        );
        return;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.warn(
          'RideLocationSync',
          'Lote GPS rejeitado role=$role status=${response.statusCode}',
        );
        return;
      }
      AppLogger.debug(
        'RideLocationSync',
        'Lote GPS aceito role=$role pontos=${batch.length} '
            'status=${response.statusCode}',
      );

      final uploadedIds = batch.map((point) => point['id']).toSet();
      final remaining = _readQueue(prefs.getString(key))
        ..removeWhere((point) => uploadedIds.contains(point['id']));
      if (remaining.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, jsonEncode(remaining));
      }
    }
  }

  List<Map<String, dynamic>> _readQueue(String? value) {
    if (value == null || value.isEmpty) return [];
    try {
      final oldestAllowed = DateTime.now().toUtc().subtract(
        const Duration(days: 30),
      );
      return (jsonDecode(value) as List)
          .whereType<Map>()
          .map((point) => Map<String, dynamic>.from(point))
          .where((point) {
            final capturedAt = DateTime.tryParse(
              point['capturedAt'] as String? ?? '',
            );
            return capturedAt != null && capturedAt.isAfter(oldestAllowed);
          })
          .toList();
    } catch (_) {
      return [];
    }
  }

  String _queueKey(String serviceId, String userId, String role) =>
      'ride_location_outbox_${role}_${userId}_$serviceId';

  void dispose() => _client.close();
}
