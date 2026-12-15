import 'package:flowai/widgets/cash_tendered_dialog.dart';
import 'package:flowai/widgets/app_ui/app_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('keeps the amount field alive while the dialog closes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    double? receivedAmount;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                receivedAmount = await showDialog<double>(
                  context: context,
                  builder: (_) =>
                      const CashTenderedDialog(fareLabel: 'R\$ 9,43'),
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
    await tester.enterText(find.byType(AppTextField), '945');
    expect(find.text('9,45'), findsOneWidget);

    await tester.tap(find.text('Confirmar recebimento'));
    await tester.pumpAndSettle();

    expect(receivedAmount, 9.45);
    expect(tester.takeException(), isNull);
  });
}
