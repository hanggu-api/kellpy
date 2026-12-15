import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/screens/provider/provider_home.dart';

void main() {
  group('shouldAutomaticallyStartRidePointOrder', () {
    test('starts a pending Point order after the ride starts', () {
      expect(
        shouldAutomaticallyStartRidePointOrder(
          status: 'IN_PROGRESS',
          paymentMethod: 'MERCADOPAGO_POINT',
          paymentStatus: 'PENDING',
          hasOrder: false,
          pointCashFallbackStatus: null,
        ),
        isTrue,
      );
    });

    test(
      'does not start before the ride begins or for another payment method',
      () {
        for (final (status, paymentMethod) in [
          ('ARRIVED', 'MERCADOPAGO_POINT'),
          ('IN_PROGRESS', 'CASH'),
        ]) {
          expect(
            shouldAutomaticallyStartRidePointOrder(
              status: status,
              paymentMethod: paymentMethod,
              paymentStatus: 'PENDING',
              hasOrder: false,
              pointCashFallbackStatus: null,
            ),
            isFalse,
          );
        }
      },
    );

    test('does not create duplicate or failed payments', () {
      for (final (paymentStatus, hasOrder) in [
        ('PAID', false),
        ('PENDING', true),
        ('FAILED', false),
      ]) {
        expect(
          shouldAutomaticallyStartRidePointOrder(
            status: 'IN_PROGRESS',
            paymentMethod: 'MERCADOPAGO_POINT',
            paymentStatus: paymentStatus,
            hasOrder: hasOrder,
            pointCashFallbackStatus: null,
          ),
          isFalse,
        );
      }
    });

    test('waits while a passenger cash fallback is being decided', () {
      for (final status in ['REQUESTED', 'PROCESSING']) {
        expect(
          shouldAutomaticallyStartRidePointOrder(
            status: 'IN_PROGRESS',
            paymentMethod: 'MERCADOPAGO_POINT',
            paymentStatus: 'PENDING',
            hasOrder: false,
            pointCashFallbackStatus: status,
          ),
          isFalse,
        );
      }
    });
  });
}
