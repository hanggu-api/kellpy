import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/app_ui/app_dialog.dart';
import 'package:flowai/screens/provider/provider_home.dart';

void main() {
  testWidgets('cash tender dialog returns the amount and closes cleanly', (
    tester,
  ) async {
    double? tenderedAmount;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                tenderedAmount = await showAppFullscreenModal<double>(
                  context: context,
                  builder: (_) =>
                      const CashTenderedDialog(fareText: 'R\$ 20,00'),
                );
              },
              child: const Text('Abrir confirmação'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir confirmação'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '25,50');
    await tester.tap(find.text('Confirmar recebimento'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tenderedAmount, 25.5);
  });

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
