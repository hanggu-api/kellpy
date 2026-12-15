import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/services/food_service.dart';

void main() {
  test('loads place details by id with authentication', () async {
    http.Request? capturedRequest;
    final service = FoodService(
      tokenProvider: () => 'test-token',
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({'id': 'place 1', 'phone': '+5599999999999'}),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    final result = await service.details('place 1');

    expect(capturedRequest?.method, 'GET');
    expect(capturedRequest?.url.pathSegments.last, 'place 1');
    expect(capturedRequest?.headers['Authorization'], 'Bearer test-token');
    expect(result, {'id': 'place 1', 'phone': '+5599999999999'});
  });
}
