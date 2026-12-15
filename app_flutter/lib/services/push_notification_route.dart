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

String? messageNotificationInboxRouteFor(Map<String, dynamic> data) {
  final type = data['type']?.toString();
  if (type == 'DRIVER_MESSAGE' || type == 'DRIVER_GROUP_MESSAGE') {
    return '/provider/notifications';
  }
  return null;
}
