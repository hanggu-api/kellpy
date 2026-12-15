import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/screens/provider/provider_home.dart';

void main() {
  test(
    'requires cash confirmation only before completing an unpaid cash ride',
    () {
      expect(
        shouldConfirmCashBeforeCompletingRide(
          status: 'IN_PROGRESS',
          paymentMethod: 'CASH',
          paymentStatus: 'PENDING',
        ),
        isTrue,
      );
      expect(
        shouldConfirmCashBeforeCompletingRide(
          status: 'IN_PROGRESS',
          paymentMethod: 'CASH',
          paymentStatus: 'PAID',
        ),
        isFalse,
      );
      expect(
        shouldConfirmCashBeforeCompletingRide(
          status: 'IN_PROGRESS',
          paymentMethod: 'MERCADOPAGO_POINT',
          paymentStatus: 'PENDING',
        ),
        isFalse,
      );
      expect(
        shouldConfirmCashBeforeCompletingRide(
          status: 'ARRIVED',
          paymentMethod: 'CASH',
          paymentStatus: 'PENDING',
        ),
        isFalse,
      );
    },
  );
}
