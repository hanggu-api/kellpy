import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/pharmacy_service.dart';

void main() {
  test('propagates unavailable pharmacy API responses', () async {
    final service = PharmacyService(
      client: MockClient((_) async => http.Response('unavailable', 503)),
      tokenProvider: () => 'session-token',
    );
    addTearDown(service.dispose);

    await expectLater(
      service.nearby(lat: -5.5, lng: -47.4),
      throwsA(isA<PharmacyServiceException>()),
    );
  });

  test(
    'rejects unauthenticated pharmacy requests instead of returning empty',
    () async {
      final service = PharmacyService(tokenProvider: () => null);
      addTearDown(service.dispose);

      await expectLater(
        service.nearby(lat: -5.5, lng: -47.4),
        throwsA(isA<PharmacyServiceException>()),
      );
    },
  );

  test('does not request medicine suggestions for short queries', () async {
    var requested = false;
    final service = PharmacyService(
      client: MockClient((_) async {
        requested = true;
        return http.Response('[]', 200);
      }),
      tokenProvider: () => 'session-token',
    );
    addTearDown(service.dispose);

    expect(await service.searchMedicines('a'), isEmpty);
    expect(requested, isFalse);
  });
}
