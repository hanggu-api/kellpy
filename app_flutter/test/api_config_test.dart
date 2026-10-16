import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/constants/api_config.dart';

void main() {
  test('debug and release use the same production API', () {
    expect(ApiConfig.baseUrl, ApiConfig.productionApiBaseUrl);
    expect(ApiConfig.wsUrl, ApiConfig.productionWsUrl);
  });

  test(
    'edge API uses the configured endpoint and keeps autocomplete compatible',
    () {
      const edgeBaseUrl = String.fromEnvironment('EDGE_API_BASE_URL');
      const autocompleteBaseUrl = String.fromEnvironment(
        'AUTOCOMPLETE_API_BASE_URL',
      );
      expect(
        ApiConfig.edgeApiBaseUrl,
        edgeBaseUrl.isNotEmpty
            ? edgeBaseUrl
            : autocompleteBaseUrl.isNotEmpty
            ? autocompleteBaseUrl
            : ApiConfig.productionEdgeApiBaseUrl,
      );
      expect(ApiConfig.autocompleteBaseUrl, ApiConfig.edgeApiBaseUrl);
    },
  );
}
