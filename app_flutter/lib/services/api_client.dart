import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';
import '../utils/app_logger.dart';

class ApiClient {
  static const String _tag = 'ApiClient';
  final http.Client _client;
  final String? Function()? _tokenProvider;

  ApiClient(this._client, {this._tokenProvider});

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (_tokenProvider != null) 'Authorization': 'Bearer ${_tokenProvider()}',
  };

  Map<String, dynamic>? _safeBody(Map<String, dynamic>? body) {
    if (body == null) return null;
    return body.map(
      (key, value) => MapEntry(
        key,
        RegExp(
              r'password|token|secret|authorization',
              caseSensitive: false,
            ).hasMatch(key)
            ? '[REDACTED]'
            : value,
      ),
    );
  }

  /// Executa a requisição com log verboso: método, URL, latência,
  /// status e body (completo em caso de erro, truncado em sucesso no modo debug).
  Future<http.Response> _send(
    String method,
    String path,
    Future<http.Response> Function(Uri, {Object? body}) fn, {
    Map<String, dynamic>? body,
  }) {
    final url = '${ApiConfig.baseUrl}$path';
    final sw = Stopwatch()..start();
    final safeBody = _safeBody(body);
    AppLogger.debug(
      _tag,
      '→ $method $url ${safeBody != null ? 'body=$safeBody' : ''}',
    );

    return fn(Uri.parse(url), body: body != null ? jsonEncode(body) : null)
        .then((resp) {
          sw.stop();
          final ms = sw.elapsedMilliseconds;
          if (resp.statusCode >= 400) {
            AppLogger.error(
              _tag,
              '← $method $url → ${resp.statusCode} (${ms}ms) | body: ${resp.body}',
            );
          } else {
            final preview = resp.body.length > 300
                ? '${resp.body.substring(0, 300)}… (${resp.body.length} chars)'
                : resp.body;
            AppLogger.debug(
              _tag,
              '← $method $url → ${resp.statusCode} (${ms}ms) | body: $preview',
            );
          }
          return resp;
        })
        .catchError((e, stack) {
          sw.stop();
          AppLogger.error(
            _tag,
            '← $method $url → EXCEÇÃO após ${sw.elapsedMilliseconds}ms',
            error: e,
            stack: stack,
          );
          throw e;
        });
  }

  Future<http.Response> get(String path) =>
      _send('GET', path, (uri, {body}) => _client.get(uri, headers: _headers));

  Future<http.Response> post(String path, {Map<String, dynamic>? body}) =>
      _send(
        'POST',
        path,
        (uri, {body}) => _client.post(uri, headers: _headers, body: body),
        body: body,
      );

  Future<http.Response> patch(String path, {Map<String, dynamic>? body}) =>
      _send(
        'PATCH',
        path,
        (uri, {body}) => _client.patch(uri, headers: _headers, body: body),
        body: body,
      );

  Future<http.Response> put(String path, {Map<String, dynamic>? body}) => _send(
    'PUT',
    path,
    (uri, {body}) => _client.put(uri, headers: _headers, body: body),
    body: body,
  );

  Future<http.Response> delete(String path) => _send(
    'DELETE',
    path,
    (uri, {body}) => _client.delete(uri, headers: _headers),
  );
}
