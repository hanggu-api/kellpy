import 'package:flowai/widgets/pagbank_card_payment_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('requires the temporary security code before paying', (
    tester,
  ) async {
    Map<String, String>? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<Map<String, String>>(
                  context: context,
                  builder: (_) => const PagBankCardPaymentDialog(
                    cards: [
                      {
                        'id': 'card-1',
                        'brand': 'visa',
                        'last4': '4242',
                        'isDefault': true,
                      },
                    ],
                  ),
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pagar'));
    await tester.pumpAndSettle();
    expect(find.text('Informe o código de 3 ou 4 dígitos'), findsOneWidget);
    expect(result, isNull);

    await tester.enterText(find.byType(TextFormField), '123');
    await tester.tap(find.text('Pagar'));
    await tester.pumpAndSettle();

    expect(result, {'savedCardId': 'card-1', 'securityCode': '123'});
  });
}
