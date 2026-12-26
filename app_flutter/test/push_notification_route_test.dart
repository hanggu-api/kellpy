import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/push_notification_route.dart';

void main() {
  group('driverOfferPushRouteFor', () {
    test('opens a tapped ride offer in the provider home', () {
      expect(
        driverOfferPushRouteFor({
          'type': 'DISPATCH',
          'offerId': 'offer-123',
          'serviceId': 'ride-123',
        }),
        '/provider/home?voiceOfferId=offer-123',
      );
    });

    test('opens a tapped delivery offer for the matching order', () {
      expect(
        driverOfferPushRouteFor({
          'type': 'STORE_DELIVERY_OFFER',
          'orderId': 'order-123',
        }),
        '/delivery-driver/home?voiceOrderId=order-123',
      );
    });

    test('encodes offer identifiers and rejects incomplete pushes', () {
      expect(
        driverOfferPushRouteFor({
          'type': 'DISPATCH',
          'offerId': 'offer/123',
          'serviceId': 'ride-123',
        }),
        '/provider/home?voiceOfferId=offer%2F123',
      );
      expect(
        driverOfferPushRouteFor({'type': 'DISPATCH', 'offerId': 'offer-123'}),
        isNull,
      );
      expect(
        driverOfferPushRouteFor({
          'type': 'STORE_DELIVERY_OFFER',
          'orderId': '',
        }),
        isNull,
      );
    });
  });

  group('driverCancellationPushRouteFor', () {
    test('opens the passenger decision for the requeued ride', () {
      expect(
        driverCancellationPushRouteFor({
          'type': 'RIDE_REQUEUED',
          'serviceId': 'ride-123',
          'retryAt': '2026-12-19T12:00:05.000Z',
        }),
        '/client/home?driverCancellationServiceId=ride-123&driverCancellationRetryAt=2026-12-19T12%3A00%3A05.000Z',
      );
    });

    test('rejects unrelated or incomplete requeue pushes', () {
      expect(
        driverCancellationPushRouteFor({
          'type': 'RIDE_CANCELLED',
          'serviceId': 'ride-123',
        }),
        isNull,
      );
      expect(driverCancellationPushRouteFor({'type': 'RIDE_REQUEUED'}), isNull);
    });
  });

  group('passengerRideCancellationPushRouteFor', () {
    test('opens the provider map with the cancelled ride ID', () {
      expect(
        passengerRideCancellationPushRouteFor({
          'type': 'PASSENGER_RIDE_CANCELLED',
          'serviceId': 'ride-123',
        }),
        '/provider/home?cancellationServiceId=ride-123',
      );
    });

    test('encodes the ride ID and rejects invalid cancellation pushes', () {
      expect(
        passengerRideCancellationPushRouteFor({
          'type': 'PASSENGER_RIDE_CANCELLED',
          'serviceId': 'ride/123',
        }),
        '/provider/home?cancellationServiceId=ride%2F123',
      );
      expect(
        passengerRideCancellationPushRouteFor({
          'type': 'RIDE_CANCELLED',
          'serviceId': 'ride-123',
        }),
        isNull,
      );
      expect(
        passengerRideCancellationPushRouteFor({
          'type': 'PASSENGER_RIDE_CANCELLED',
          'serviceId': '',
        }),
        isNull,
      );
    });
  });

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

  group('storeAppointmentPushRouteFor', () {
    test('opens the merchant agenda for new appointment alerts', () {
      expect(
        storeAppointmentPushRouteFor({
          'type': 'STORE_APPOINTMENT_REQUEST',
        }),
        '/store-owner/home',
      );
    });

    test('opens the store for customer appointment status updates', () {
      expect(
        storeAppointmentPushRouteFor({
          'type': 'STORE_APPOINTMENT_STATUS',
          'storeSlug': 'salao/centro',
        }),
        '/loja/salao%2Fcentro',
      );
    });

    test('rejects incomplete and unrelated appointment notifications', () {
      expect(
        storeAppointmentPushRouteFor({
          'type': 'STORE_APPOINTMENT_STATUS',
        }),
        isNull,
      );
      expect(
        storeAppointmentPushRouteFor({'type': 'STORE_ORDER_STATUS'}),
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
