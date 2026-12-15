import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../constants/api_config.dart';
import '../providers/auth_provider.dart';

Future<String> resolveAppRouteLink(
  BuildContext context,
  String key, {
  Map<String, String> queryParameters = const {},
}) async {
  final fallback = key == 'client.request_moto'
      ? Uri(
          path: '/client/home',
          queryParameters: {...queryParameters, 'rideRequest': 'moto'},
        ).toString()
      : Uri(
          path: '/client/home',
          queryParameters: {...queryParameters, 'rideRequest': 'carro'},
        ).toString();

  try {
    final token = context.read<AuthProvider?>()?.token;
    final query = <String, String>{'key': key, ...queryParameters};
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}/app-links/resolve',
    ).replace(queryParameters: query);
    final response = await http.get(
      uri,
      headers: {
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return fallback;
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return fallback;
    final targetPath = decoded['targetPath'];
    if (targetPath is! String || !targetPath.startsWith('/')) return fallback;
    return targetPath;
  } catch (_) {
    return fallback;
  }
}
