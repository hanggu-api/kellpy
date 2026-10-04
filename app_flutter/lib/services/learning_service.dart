import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';

typedef LearningTokenProvider = String? Function();

class LearningService {
  LearningService._();

  static final LearningService instance = LearningService._();

  static const Duration _timeout = Duration(seconds: 10);

  Future<Map<String, String>> _headers(LearningTokenProvider? tokenProvider) async {
    final token = tokenProvider?.call();
    return {
      'Content-Type': 'application/json',
      if (token?.isNotEmpty ?? false) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> sendFeedback({
    required String query,
    String? selectedId,
    required bool useful,
  }) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/feedback');
      final payload = <String, dynamic>{
        'query': query,
        'useful': useful,
      };
      if (selectedId != null && selectedId.isNotEmpty) {
        payload['selectedId'] = selectedId;
      }

      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(_timeout);

      if (response.statusCode != 204 && response.statusCode != 200) {
        AppLogger.warn(
          'LearningService',
          'Feedback HTTP ${response.statusCode}: ${response.body}',
        );
      }
    } catch (e, s) {
      AppLogger.error('LearningService', 'Falha ao enviar feedback', error: e, stack: s);
    }
  }

  Future<void> registerSelection({
    required String query,
    required String intent,
    required String label,
    LearningTokenProvider? tokenProvider,
  }) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/select');
      final response = await http.post(
        uri,
        headers: await _headers(tokenProvider),
        body: jsonEncode({
          'query': query,
          'intent': intent,
          'label': label,
        }),
      ).timeout(_timeout);

      if (response.statusCode != 204 && response.statusCode != 200) {
        AppLogger.warn(
          'LearningService',
          'Select HTTP ${response.statusCode}: ${response.body}',
        );
      }
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao registrar seleção', error: e, stack: s,
      );
    }
  }

  Future<Map<String, dynamic>?> getIndexStats() async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/index/stats');
      final response = await http.get(
        uri,
        headers: {'Content-Type': 'application/json'},
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao obter stats', error: e, stack: s,
      );
      return null;
    }
  }

  Future<Map<String, dynamic>?> getTopIndex() async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/index/top');
      final response = await http.get(
        uri,
        headers: {'Content-Type': 'application/json'},
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao obter índice', error: e, stack: s,
      );
      return null;
    }
  }

  Future<void> retrainModel() async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/retrain');
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
      ).timeout(_timeout);

      if (response.statusCode != 200) {
        AppLogger.warn(
          'LearningService',
          'Retrain HTTP ${response.statusCode}: ${response.body}',
        );
      } else {
        AppLogger.debug(
          'LearningService',
          'Retrain concluído: ${response.body}',
        );
      }
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao retreinar modelo', error: e, stack: s,
      );
    }
  }
}
