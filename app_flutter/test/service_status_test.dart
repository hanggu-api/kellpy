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
}
