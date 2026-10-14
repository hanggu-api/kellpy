import 'package:flowai/widgets/ride_payment_method_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('distributes payment methods evenly across available width', (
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

    final buttonSizes = [
      tester.getSize(find.byKey(const ValueKey('payment-method-CARD'))),
      tester.getSize(find.byKey(const ValueKey('payment-method-PIX'))),
      tester.getSize(find.byKey(const ValueKey('payment-method-CASH'))),
    ];
    expect(buttonSizes.map((size) => size.width).toSet(), hasLength(1));
    expect(buttonSizes.map((size) => size.height), everyElement(48));
    expect(find.byKey(const ValueKey('payment-machine-icon')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('payment-method-CASH')));
    expect(selectedMethod, 'CASH');
  });

  testWidgets('shows PagBank methods for an existing PagBank ride', (
    tester,
  ) async {
    String? selectedMethod;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: RidePaymentMethodSelector(
              selectedMethod: 'PAGBANK_PIX',
              includePagBankMethods: true,
              onChanged: (method) => selectedMethod = method,
            ),
          ),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('payment-method-PAGBANK_PIX')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('payment-method-PAGBANK_CARD')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('payment-method-PAGBANK_CARD')));
    expect(selectedMethod, 'PAGBANK_CARD');
  });
}
