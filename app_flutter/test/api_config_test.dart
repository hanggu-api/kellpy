import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/constants/api_config.dart';

void main() {
  test('debug and release use the same production API', () {
    expect(ApiConfig.baseUrl, ApiConfig.productionApiBaseUrl);
    expect(ApiConfig.wsUrl, ApiConfig.productionWsUrl);
  });
}
