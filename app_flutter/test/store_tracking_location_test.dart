import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/models/store.dart';

void main() {
  group('StoreTrackingLocation freshness', () {
    test('reads the storefront slug', () {
      final location = StoreTrackingLocation.fromJson({
        'name': 'Farmácia Central',
        'slug': 'farmacia-central',
      });

      expect(location.slug, 'farmacia-central');
    });

    test('treats a recent GPS sample as live', () {
      final location = StoreTrackingLocation(
        locationUpdatedAt: DateTime.now().toUtc(),
      );

      expect(location.isLocationStale, isFalse);
    });

    test('treats a GPS sample older than 20 seconds as stale', () {
      final location = StoreTrackingLocation(
        locationUpdatedAt: DateTime.now().toUtc().subtract(
          const Duration(seconds: 21),
        ),
      );

      expect(location.isLocationStale, isTrue);
    });

    test('treats a missing GPS timestamp as stale', () {
      const location = StoreTrackingLocation();

      expect(location.isLocationStale, isTrue);
    });
  });
}
