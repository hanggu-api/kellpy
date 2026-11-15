import 'dart:math' as math;

int? estimateRideLegMinutes(double? distanceKm) {
  if (distanceKm == null || distanceKm <= 0) return null;
  return math.max(1, (distanceKm / 30 * 60).ceil());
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
