String? clientStartupFlowRoute({
  required bool hasActiveStoreOrder,
  String? activeRideId,
}) {
  if (hasActiveStoreOrder) return '/client/store-orders';
  if (activeRideId == null || activeRideId.isEmpty) return null;
  return '/client/home?trackingRide=${Uri.encodeComponent(activeRideId)}';
}

Future<String?> resolveClientStartupFlow({
  required Future<bool> Function() hasActiveStoreOrder,
  required Future<String?> Function() activeRideId,
  required void Function(Object error, StackTrace stack) onError,
}) async {
  var storeOrderIsActive = false;
  try {
    storeOrderIsActive = await hasActiveStoreOrder();
  } catch (error, stack) {
    onError(error, stack);
  }
  if (storeOrderIsActive) {
    return clientStartupFlowRoute(hasActiveStoreOrder: true);
  }

  try {
    return clientStartupFlowRoute(
      hasActiveStoreOrder: false,
      activeRideId: await activeRideId(),
    );
  } catch (error, stack) {
    onError(error, stack);
    return null;
  }
}
