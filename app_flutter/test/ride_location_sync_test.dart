import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flowai/services/ride_location_sync.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'keeps location queued offline and removes it after replay succeeds',
    () async {
      SharedPreferences.setMockInitialValues({});
      var online = false;
      var uploadedPoints = 0;
      Map<String, dynamic>? uploadedPoint;
      final client = MockClient((request) async {
        if (!online) throw http.ClientException('offline', request.url);
        expect(request.url.path, endsWith('/services/ride-1/locations'));
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        final points = (payload['points'] as List).cast<Map>();
        uploadedPoints = points.length;
        uploadedPoint = Map<String, dynamic>.from(points.single);
        return http.Response('{"stored":1}', 200);
      });
      final sync = RideLocationSync(
        tokenProvider: () => 'test-token',
        client: client,
      );
      const queueKey = 'ride_location_outbox_CLIENT_client-1_ride-1';

      await sync.record(
        serviceId: 'ride-1',
        userId: 'client-1',
        role: 'CLIENT',
        lat: -7.11,
        lng: -48.21,
        capturedAt: DateTime.now().toUtc(),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(queueKey), isNotNull);

      online = true;
      await sync.flush(serviceId: 'ride-1', userId: 'client-1', role: 'CLIENT');

      expect(uploadedPoints, 1);
      expect(uploadedPoint?['streamId'], isA<String>());
      expect(uploadedPoint?['sequence'], 1);
      expect(uploadedPoint?['accuracyM'], 100);
      expect(prefs.getString(queueKey), isNull);
      sync.dispose();
    },
  );

  test(
    'drops expired local samples without blocking newer synchronization',
    () async {
      const queueKey = 'ride_location_outbox_CLIENT_client-1_ride-1';
      SharedPreferences.setMockInitialValues({
        queueKey: jsonEncode([
          {
            'id': 'expired-point',
            'lat': -7.11,
            'lng': -48.21,
            'capturedAt': DateTime.now()
                .subtract(const Duration(days: 31))
                .toUtc()
                .toIso8601String(),
          },
        ]),
      });
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response('{"stored":1}', 200);
      });
      final sync = RideLocationSync(
        tokenProvider: () => 'test-token',
        client: client,
      );

      await sync.flush(serviceId: 'ride-1', userId: 'client-1', role: 'CLIENT');

      expect(requests, 0);
      expect(
        (await SharedPreferences.getInstance()).getString(queueKey),
        isNull,
      );
      sync.dispose();
    },
  );

  test(
    'clears only the location outbox owned by the logging-out user',
    () async {
      const userOneClient = 'ride_location_outbox_CLIENT_user-1_ride-1';
      const userOneProvider = 'ride_location_outbox_PROVIDER_user-1_ride-2';
      const userTwoClient = 'ride_location_outbox_CLIENT_user-2_ride-3';
      SharedPreferences.setMockInitialValues({
        userOneClient: '[]',
        userOneProvider: '[]',
        userTwoClient: '[]',
      });

      await RideLocationSync.clearForUser('user-1');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(userOneClient), isNull);
      expect(prefs.getString(userOneProvider), isNull);
      expect(prefs.getString(userTwoClient), '[]');
    },
  );
}
