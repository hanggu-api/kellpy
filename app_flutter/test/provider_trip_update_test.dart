import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/provider_trip_update.dart';

void main() {
  test(
    'merges the updated trip into its offer without changing other offers',
    () {
      final offers = [
        {
          'offerId': 'offer-1',
          'service': {'id': 'ride-1', 'status': 'ACCEPTED', 'title': 'Corrida'},
        },
        {
          'offerId': 'offer-2',
          'service': {'id': 'ride-2', 'status': 'ACCEPTED'},
        },
      ];

      final updated = mergeProviderTripUpdateIntoOffers(offers, {
        'id': 'ride-1',
        'status': 'ARRIVED',
        'arrivedAt': '2026-12-08T18:00:00.000Z',
      });

      expect(updated[0]['offerId'], 'offer-1');
      expect(updated[0]['service'], {
        'id': 'ride-1',
        'status': 'ARRIVED',
        'title': 'Corrida',
        'arrivedAt': '2026-12-08T18:00:00.000Z',
      });
      expect(updated[1], same(offers[1]));
      expect(offers[0]['service'], {
        'id': 'ride-1',
        'status': 'ACCEPTED',
        'title': 'Corrida',
      });
    },
  );
}
