import 'package:flowai/widgets/ride_payment_method_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('offers cash for rides using a retired payment method', (
    tester,
  ) async {
    String? selectedMethod;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: RidePaymentMethodSelector(
              selectedMethod: 'PIX',
              onChanged: (method) => selectedMethod = method,
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('payment-method-CASH')), findsOneWidget);
    expect(find.byKey(const ValueKey('payment-method-CARD')), findsNothing);
    expect(find.byKey(const ValueKey('payment-method-PIX')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('payment-method-CASH')));
    expect(selectedMethod, 'CASH');
  });
}
