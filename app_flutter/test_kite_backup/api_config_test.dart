import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/constants/api_config.dart';

const _apiBaseUrl = String.fromEnvironment('API_BASE_URL');
const _wsBaseUrl = String.fromEnvironment('WS_BASE_URL');
const _edgeApiBaseUrl = String.fromEnvironment('EDGE_API_BASE_URL');

void main() {
  test('production endpoints are the default unless explicitly overridden', () {
    expect(
      ApiConfig.baseUrl,
      _apiBaseUrl.isEmpty
          ? ApiConfig.productionApiBaseUrl
          : _apiBaseUrl,
    );
    expect(ApiConfig.storeApiBaseUrl, ApiConfig.baseUrl);
    expect(
      ApiConfig.edgeApiBaseUrl,
      _edgeApiBaseUrl.isNotEmpty
          ? _edgeApiBaseUrl
          : ApiConfig.productionEdgeApiBaseUrl,
    );
    expect(ApiConfig.autocompleteBaseUrl, ApiConfig.baseUrl);
    expect(
      ApiConfig.wsUrl,
      _wsBaseUrl.isEmpty
          ? ApiConfig.productionWsUrl
          : _wsBaseUrl,
    );
  });

  test('offline-safe local layouts are enabled unless explicitly required', () {
    expect(ApiConfig.requireDatabaseLayouts, isFalse);
  });
}
