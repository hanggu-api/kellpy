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

  group('conversationPushRouteFor', () {
    test('routes a driver direct message to its conversation', () {
      expect(
        conversationPushRouteFor({
          'type': 'DRIVER_MESSAGE',
          'conversationId': 'conversation-123',
        }),
        '/provider/network/chat/conversation-123',
      );
    });

    test('routes a driver group message to its group', () {
      expect(
        conversationPushRouteFor({
          'type': 'DRIVER_GROUP_MESSAGE',
          'groupId': 'group-123',
        }),
        '/provider/network/group-chat/group-123',
      );
    });

    test('routes store and courier messages to the matching order channel', () {
      expect(
        conversationPushRouteFor({
          'type': 'STORE_ORDER_CHAT_MESSAGE',
          'orderId': 'order-123',
          'channel': 'COURIER',
        }),
        '/store-order-chat/order-123/courier',
      );
      expect(
        conversationPushRouteFor({
          'type': 'STORE_ORDER_CHAT_MESSAGE',
          'orderId': 'order-123',
          'channel': 'STORE',
        }),
        '/store-order-chat/order-123/store',
      );
    });

    test('rejects missing conversation IDs and invalid order channels', () {
      expect(conversationPushRouteFor({'type': 'DRIVER_MESSAGE'}), isNull);
      expect(
        conversationPushRouteFor({
          'type': 'STORE_ORDER_CHAT_MESSAGE',
          'orderId': 'order-123',
          'channel': 'UNKNOWN',
        }),
        isNull,
      );
    });
  });

  group('messageNotificationInboxRouteFor', () {
    test('opens the notification inbox for direct driver messages', () {
      expect(
        messageNotificationInboxRouteFor({
          'type': 'DRIVER_MESSAGE',
          'conversationId': 'conversation-123',
        }),
        '/provider/notifications',
      );
    });

    test('opens the notification inbox for driver group messages', () {
      expect(
        messageNotificationInboxRouteFor({
          'type': 'DRIVER_GROUP_MESSAGE',
          'groupId': 'group-123',
        }),
        '/provider/notifications',
      );
    });

    test('does not redirect unrelated notifications to the inbox', () {
      expect(messageNotificationInboxRouteFor({'type': 'RIDE_STATUS'}), isNull);
    });
  });
}
