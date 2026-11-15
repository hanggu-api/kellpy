import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../theme/app_appearance.dart';

class AppAppearanceService {
  AppAppearanceService({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;

  Future<AppAppearanceConfig> load(String audience) async {
    if (audience != 'CLIENT' && audience != 'PROVIDER') {
      throw ArgumentError.value(audience, 'audience', 'Audiência inválida');
    }
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}/layout/appearance',
    ).replace(queryParameters: {'audience': audience});
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw HttpException(
        'Falha ao carregar aparência publicada (${response.statusCode}).',
        uri: uri,
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Resposta de aparência inválida.');
    }
    return AppAppearanceConfig.fromJson(decoded);
  }

  void close() => _client.close();
}
