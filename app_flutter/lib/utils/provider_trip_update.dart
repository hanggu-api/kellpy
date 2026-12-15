List<Map<String, dynamic>> mergeProviderTripUpdateIntoOffers(
  List<Map<String, dynamic>> offers,
  Map<String, dynamic> updatedTrip,
) {
  final tripId = updatedTrip['id'];
  return offers.map((offer) {
    final service = offer['service'];
    if (service is! Map || service['id'] != tripId) return offer;
    return {
      ...offer,
      'service': {...Map<String, dynamic>.from(service), ...updatedTrip},
    };
  }).toList();
}
