import 'driver_offer_notification.dart';

String? driverOfferPushRouteFor(Map<String, dynamic> data) {
  final type = data['type']?.toString();
  if (type == 'DISPATCH') {
    final offer = DriverOfferNotificationData.tryParse(data);
    if (offer == null) return null;
    return Uri(
      path: '/provider/home',
      queryParameters: {'voiceOfferId': offer.offerId},
    ).toString();
  }

  if (type == 'STORE_DELIVERY_OFFER') {
    final orderId = data['orderId']?.toString().trim() ?? '';
    if (orderId.isEmpty) return null;
    return Uri(
      path: '/delivery-driver/home',
      queryParameters: {'voiceOrderId': orderId},
    ).toString();
  }
  return null;
}

String? driverCancellationPushRouteFor(Map<String, dynamic> data) {
  if (data['type'] != 'RIDE_REQUEUED') return null;

  final serviceId = data['serviceId']?.toString();
  if (serviceId == null || serviceId.isEmpty) return null;

  final retryAt = data['retryAt']?.toString();
  return Uri(
    path: '/client/home',
    queryParameters: {
      'driverCancellationServiceId': serviceId,
      if (retryAt != null && retryAt.isNotEmpty)
        'driverCancellationRetryAt': retryAt,
    },
  ).toString();
}

String? passengerRideCancellationPushRouteFor(Map<String, dynamic> data) {
  if (data['type'] != 'PASSENGER_RIDE_CANCELLED') return null;

  final serviceId = data['serviceId']?.toString();
  if (serviceId == null || serviceId.isEmpty) return null;

  return Uri(
    path: '/provider/home',
    queryParameters: {'cancellationServiceId': serviceId},
  ).toString();
}

String? rideChatPushRouteFor(Map<String, dynamic> data) {
  final type = data['type']?.toString();
  if (type != 'RIDE_CHAT_MESSAGE' && data['screen'] != 'ride_chat') {
    return null;
  }

  final serviceId = data['serviceId']?.toString();
  if (serviceId == null || serviceId.isEmpty) return null;

  final routeAudience = switch (data['audience']?.toString()) {
    'CLIENT' => 'client',
    'PROVIDER' => 'provider',
    _ => null,
  };
  if (routeAudience == null) return null;

  return '/$routeAudience/ride-chat/${Uri.encodeComponent(serviceId)}';
}

String? conversationPushRouteFor(Map<String, dynamic> data) {
  final type = data['type']?.toString();
  final id = switch (type) {
    'DRIVER_MESSAGE' =>
      data['conversationId']?.toString() ?? data['connectionId']?.toString(),
    'DRIVER_GROUP_MESSAGE' =>
      data['groupId']?.toString() ?? data['connectionId']?.toString(),
    _ => null,
  };
  if (id != null && id.isNotEmpty) {
    final route = type == 'DRIVER_GROUP_MESSAGE' ? 'group-chat' : 'chat';
    return '/provider/network/$route/${Uri.encodeComponent(id)}';
  }

  if (type != 'STORE_ORDER_CHAT_MESSAGE') return null;
  final orderId = data['orderId']?.toString();
  final channel = data['channel']?.toString().toLowerCase();
  if (orderId == null ||
      orderId.isEmpty ||
      (channel != 'store' && channel != 'courier')) {
    return null;
  }
  return '/store-order-chat/${Uri.encodeComponent(orderId)}/$channel';
}

String? storeAppointmentPushRouteFor(Map<String, dynamic> data) {
  switch (data['type']?.toString()) {
    case 'STORE_APPOINTMENT_REQUEST':
      return '/store-owner/home';
    case 'STORE_APPOINTMENT_STATUS':
      final slug = data['storeSlug']?.toString().trim() ?? '';
      if (slug.isEmpty) return null;
      return '/loja/${Uri.encodeComponent(slug)}';
    default:
      return null;
  }
}

String? messageNotificationInboxRouteFor(Map<String, dynamic> data) {
  final type = data['type']?.toString();
  if (type == 'DRIVER_MESSAGE' || type == 'DRIVER_GROUP_MESSAGE') {
    return '/provider/notifications';
  }
  return null;
}
