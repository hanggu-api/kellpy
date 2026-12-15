import 'package:flowai/utils/ride_fare_quote.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('does not require confirmation when there are no pending balances', () {
    expect(hasPendingRideBalance(cancellationFee: 0, cardBalance: 0), isFalse);
  });

  test('requires confirmation when either balance is pending', () {
    expect(hasPendingRideBalance(cancellationFee: 1, cardBalance: 0), isTrue);
    expect(
      hasPendingRideBalance(cancellationFee: 0, cardBalance: 0.01),
      isTrue,
    );
  });
}
