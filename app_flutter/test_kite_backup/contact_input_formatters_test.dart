import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/contact_input_formatters.dart';

void main() {
  group('BrazilianPhoneInputFormatter', () {
    const formatter = BrazilianPhoneInputFormatter();

    test('formats Brazilian mobile and limits input to eleven digits', () {
      final result = formatter.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(
          text: '11987654321000',
          selection: TextSelection.collapsed(offset: 14),
        ),
      );

      expect(result.text, '(11) 98765-4321');
      expect(result.selection.extentOffset, result.text.length);
    });

    test('formats Brazilian landline', () {
      final result = formatter.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(
          text: '1132345678',
          selection: TextSelection.collapsed(offset: 10),
        ),
      );

      expect(result.text, '(11) 3234-5678');
    });

    test('removes the Brazilian country prefix from an autofilled number', () {
      final result = formatter.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(
          text: '+5511987654321',
          selection: TextSelection.collapsed(offset: 14),
        ),
      );

      expect(result.text, '(11) 98765-4321');
    });
  });

  test('removes email whitespace without changing its casing', () {
    const formatter = EmailAddressInputFormatter();
    final result = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: ' Alice @Example.COM ',
        selection: TextSelection.collapsed(offset: 20),
      ),
    );

    expect(result.text, 'Alice@Example.COM');
    expect(result.selection.extentOffset, result.text.length);
  });
}
