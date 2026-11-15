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
