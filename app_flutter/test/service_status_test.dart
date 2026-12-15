import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/service_status.dart';

void main() {
  test('allows canceling a cash ride while payment is being authorized', () {
    expect(canCancelService('PAYMENT_AUTHORIZING'), isTrue);
    expect(canCancelService('PENDING'), isTrue);
  });

  test('does not allow canceling a ride that is already terminal', () {
    expect(canCancelService('CANCELLED'), isFalse);
    expect(canCancelService('COMPLETED'), isFalse);
    expect(canCancelService('EXPIRED'), isFalse);
  });

  test('recognizes active ride statuses and excludes terminal statuses', () {
    expect(isActiveServiceStatus('ARRIVED'), isTrue);
    expect(isActiveServiceStatus('IN_PROGRESS'), isTrue);
    expect(isActiveServiceStatus('COMPLETED'), isFalse);
    expect(isActiveServiceStatus('CANCELLED'), isFalse);
  });

  test('provides a passenger message when a ride is cancelled or expires', () {
    expect(clientRideEndedMessage('CANCELLED'), contains('encerrada'));
    expect(clientRideEndedMessage('EXPIRED'), contains('terminou'));
    expect(clientRideEndedMessage('COMPLETED'), isNull);
  });

  test('allows ride rating only after completion and payment confirmation', () {
    expect(
      canRateCompletedRide(status: 'COMPLETED', paymentStatus: 'PENDING'),
      isFalse,
    );
    expect(
      canRateCompletedRide(status: 'COMPLETED', paymentStatus: 'PAID'),
      isTrue,
    );
    expect(
      canRateCompletedRide(status: 'IN_PROGRESS', paymentStatus: 'PAID'),
      isFalse,
    );
  });
}
