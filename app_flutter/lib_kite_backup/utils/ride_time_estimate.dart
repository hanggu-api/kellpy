import 'dart:math' as math;

int? estimateRideLegMinutes(double? distanceKm) {
  if (distanceKm == null || distanceKm <= 0) return null;
  return math.max(1, (distanceKm / 30 * 60).ceil());
}

int? estimatePickupArrivalMinutes({
  required double? distanceKm,
  required double? speedKmh,
  required bool isMoto,
}) {
  if (distanceKm == null || !distanceKm.isFinite || distanceKm <= 0) {
    return null;
  }
  final reportedSpeed = speedKmh != null && speedKmh.isFinite && speedKmh > 0
      ? speedKmh
      : null;
  final averageSpeed = (reportedSpeed ?? (isMoto ? 32.0 : 25.0)).clamp(
    5.0,
    120.0,
  );
  return math.max(1, (distanceKm / averageSpeed * 60).ceil());
}

int? estimateOfferTotalMinutes({
  required double? pickupDistanceKm,
  required double? passengerTripDistanceKm,
}) {
  final pickupMinutes = estimateRideLegMinutes(pickupDistanceKm);
  final passengerTripMinutes = estimateRideLegMinutes(passengerTripDistanceKm);
  if (pickupMinutes == null || passengerTripMinutes == null) return null;
  return pickupMinutes + passengerTripMinutes;
}

double? estimateOfferTotalDistanceKm({
  required double? pickupDistanceKm,
  required double? passengerTripDistanceKm,
}) {
  if (pickupDistanceKm == null ||
      passengerTripDistanceKm == null ||
      !pickupDistanceKm.isFinite ||
      !passengerTripDistanceKm.isFinite ||
      pickupDistanceKm < 0 ||
      passengerTripDistanceKm < 0) {
    return null;
  }
  return pickupDistanceKm + passengerTripDistanceKm;
}
