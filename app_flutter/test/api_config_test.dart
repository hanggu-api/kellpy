import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/constants/api_config.dart';

void main() {
  test('usa a API de staging no debug quando nao ha URLs locais injetadas', () {
    expect(
      ApiConfig.baseUrl,
      ApiConfig.stagingApiBaseUrl,
    );
    expect(
      ApiConfig.wsUrl,
      ApiConfig.stagingWsUrl,
    );
  });
}
