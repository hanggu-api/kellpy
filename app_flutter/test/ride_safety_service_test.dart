import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/constants/api_config.dart';
import 'package:flowai/services/ride_safety_service.dart';

void main() {
  group('ride share links', () {
    test('creates and revokes an authenticated link', () async {
      final requests = <http.Request>[];
      final token = List.filled(64, 'a').join();
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST') {
          return http.Response(
            '{"url":"https://example.test/ride-share/$token"}',
            201,
          );
        }
        return http.Response('', 204);
      });
      final service = RideSafetyService(token: 'access-token', client: client);

      final url = await service.createShareLink('ride-1');
      await service.revokeShareLink('ride-1');

      expect(url, 'https://example.test/ride-share/$token');
      expect(requests, hasLength(2));
      expect(requests[0].method, 'POST');
      expect(
        requests[0].url,
        Uri.parse('${ApiConfig.baseUrl}/services/ride-1/share-link'),
      );
      expect(requests[0].headers['Authorization'], 'Bearer access-token');
      expect(requests[1].method, 'DELETE');
      expect(
        requests[1].url,
        Uri.parse('${ApiConfig.baseUrl}/services/ride-1/share-link'),
      );
      expect(requests[1].headers['Authorization'], 'Bearer access-token');
    });

    test('reports failed link revocation', () async {
      final service = RideSafetyService(
        token: 'access-token',
        client: MockClient(
          (_) async => http.Response('{"error":"Acesso negado"}', 403),
        ),
      );

      await expectLater(
        service.revokeShareLink('ride-1'),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains('Acesso negado'),
          ),
        ),
      );
    });
  });

  test('encodes the ride ID in the SOS request path', () async {
    http.Request? sentRequest;
    final service = RideSafetyService(
      token: 'access-token',
      client: MockClient((request) async {
        sentRequest = request;
        return http.Response('{"acceptedByProvider":1}', 202);
      }),
    );

    await service.sendSos('ride/with space');

    expect(
      sentRequest?.url,
      Uri.parse('${ApiConfig.baseUrl}/services/ride%2Fwith%20space/sos'),
    );
    expect(sentRequest?.headers['Authorization'], 'Bearer access-token');
  });
}
