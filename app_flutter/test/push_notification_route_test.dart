import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/push_notification_route.dart';

void main() {
  group('rideChatPushRouteFor', () {
    test('routes a passenger chat push to its ride chat', () {
      expect(
        rideChatPushRouteFor({
          'type': 'RIDE_CHAT_MESSAGE',
          'serviceId': 'ride-123',
          'audience': 'CLIENT',
        }),
        '/client/ride-chat/ride-123',
      );
    });

    test('routes a driver chat push to its ride chat', () {
      expect(
        rideChatPushRouteFor({
          'screen': 'ride_chat',
          'serviceId': 'ride-123',
          'audience': 'PROVIDER',
        }),
        '/provider/ride-chat/ride-123',
      );
    });

    test('encodes the ride ID in the destination', () {
      expect(
        rideChatPushRouteFor({
          'type': 'RIDE_CHAT_MESSAGE',
          'serviceId': 'ride/123',
          'audience': 'CLIENT',
        }),
        '/client/ride-chat/ride%2F123',
      );
    });

    test('rejects incomplete or non-chat payloads', () {
      expect(rideChatPushRouteFor({'type': 'RIDE_CHAT_MESSAGE'}), isNull);
      expect(
        rideChatPushRouteFor({
          'type': 'RIDE_CHAT_MESSAGE',
          'serviceId': 'ride-123',
          'audience': 'UNKNOWN',
        }),
        isNull,
      );
      expect(
        rideChatPushRouteFor({
          'type': 'RIDE_STATUS',
          'serviceId': 'ride-123',
          'audience': 'CLIENT',
        }),
        isNull,
      );
    });
  });
}
