import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/constants/api_config.dart';

const _apiBaseUrl = String.fromEnvironment('API_BASE_URL');
const _wsBaseUrl = String.fromEnvironment('WS_BASE_URL');

void main() {
  test('API endpoints use overrides or the configured production Workers', () {
    expect(
      ApiConfig.baseUrl,
      _apiBaseUrl.isEmpty
          ? 'https://uber-backend.carrobomebarato.workers.dev/api/v1'
          : _apiBaseUrl,
    );
    expect(ApiConfig.storeApiBaseUrl, ApiConfig.baseUrl);
    expect(
      ApiConfig.edgeApiBaseUrl,
      'https://velodireto-store-autocomplete.carrobomebarato.workers.dev/api/v1',
    );
    expect(ApiConfig.autocompleteBaseUrl, ApiConfig.edgeApiBaseUrl);
    expect(
      ApiConfig.wsUrl,
      _wsBaseUrl.isEmpty
          ? 'wss://uber-backend.carrobomebarato.workers.dev/ws'
          : _wsBaseUrl,
    );
  });

  test('offline-safe local layouts are enabled unless explicitly required', () {
    expect(ApiConfig.requireDatabaseLayouts, isFalse);
  });
}
