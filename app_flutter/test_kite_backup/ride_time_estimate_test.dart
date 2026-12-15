import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/ride_time_estimate.dart';

void main() {
  test(
    'total offer time sums the pickup and passenger trip legs once each',
    () {
      expect(
        estimateOfferTotalMinutes(
          pickupDistanceKm: 0.6,
          passengerTripDistanceKm: 0.8,
        ),
        4,
      );
    },
  );

  test('pickup ETA uses driver speed and the vehicle fallback speed', () {
    expect(
      estimatePickupArrivalMinutes(distanceKm: 2, speedKmh: 30, isMoto: false),
      4,
    );
    expect(
      estimatePickupArrivalMinutes(distanceKm: 2, speedKmh: null, isMoto: true),
      4,
    );
  });

  test('pickup ETA is omitted when distance is unavailable or invalid', () {
    expect(
      estimatePickupArrivalMinutes(
        distanceKm: null,
        speedKmh: 25,
        isMoto: false,
      ),
      isNull,
    );
    expect(
      estimatePickupArrivalMinutes(
        distanceKm: double.nan,
        speedKmh: 25,
        isMoto: false,
      ),
      isNull,
    );
  });

  test('total offer distance sums the pickup and passenger trip legs', () {
    expect(
      estimateOfferTotalDistanceKm(
        pickupDistanceKm: 0.6,
        passengerTripDistanceKm: 0.8,
      ),
      closeTo(1.4, 0.0001),
    );
  });

  test('does not report a complete distance when either leg is unknown', () {
    expect(
      estimateOfferTotalDistanceKm(
        pickupDistanceKm: 0.6,
        passengerTripDistanceKm: null,
      ),
      isNull,
    );
  });

  test('does not show a total when a route distance is unavailable', () {
    expect(
      estimateOfferTotalMinutes(
        pickupDistanceKm: 0.6,
        passengerTripDistanceKm: null,
      ),
      isNull,
    );
  });
}
