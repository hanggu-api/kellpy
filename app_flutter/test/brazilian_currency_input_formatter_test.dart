import 'package:flowai/utils/brazilian_currency_input_formatter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('formats entered digits as Brazilian currency cents', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextField(
            controller: controller,
            inputFormatters: const [BrazilianCurrencyInputFormatter()],
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), '945');
    expect(controller.text, '9,45');

    await tester.enterText(find.byType(TextField), '123456');
    expect(controller.text, '1.234,56');
  });

  test('keeps an empty input empty', () {
    const formatter = BrazilianCurrencyInputFormatter();
    final result = formatter.formatEditUpdate(
      const TextEditingValue(text: '1,00'),
      const TextEditingValue(),
    );

    expect(result.text, isEmpty);
  });
}
