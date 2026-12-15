import 'package:flutter/services.dart';

class BrazilianPhoneInputFormatter extends TextInputFormatter {
  const BrazilianPhoneInputFormatter();

  static String digitsOnly(String? value) =>
      (value ?? '').replaceAll(RegExp(r'\D'), '');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = digitsOnly(newValue.text);
    final hasBrazilCountryCode = newValue.text.trimLeft().startsWith('+55');
    if (hasBrazilCountryCode && digits.length >= 2) {
      digits = digits.substring(2);
    }
    if (digits.length > 11) digits = digits.substring(0, 11);

    final text = _format(digits);
    int mapOffset(int offset) {
      if (offset < 0) return offset;
      final sourceOffset = offset.clamp(0, newValue.text.length).toInt();
      var digitCount = digitsOnly(
        newValue.text.substring(0, sourceOffset),
      ).length;
      if (hasBrazilCountryCode) digitCount = (digitCount - 2).clamp(0, 11);
      digitCount = digitCount.clamp(0, digits.length);
      if (digitCount == 0) return 0;

      var seen = 0;
      for (var index = 0; index < text.length; index++) {
        if (RegExp(r'\d').hasMatch(text[index]) && ++seen == digitCount) {
          return index + 1;
        }
      }
      return text.length;
    }

    final selection = newValue.selection;
    return TextEditingValue(
      text: text,
      selection: TextSelection(
        baseOffset: mapOffset(selection.baseOffset),
        extentOffset: mapOffset(selection.extentOffset),
        affinity: selection.affinity,
        isDirectional: selection.isDirectional,
      ),
      composing: TextRange.empty,
    );
  }

  String _format(String digits) {
    if (digits.length < 2) return digits;
    final areaCode = digits.substring(0, 2);
    if (digits.length == 2) return '($areaCode)';

    final subscriber = digits.substring(2);
    final mobile = digits.length > 10 || subscriber.startsWith('9');
    final splitAt = mobile ? 5 : 4;
    final formattedSubscriber = subscriber.length > splitAt
        ? '${subscriber.substring(0, splitAt)}-${subscriber.substring(splitAt)}'
        : subscriber;
    return '($areaCode) $formattedSubscriber';
  }
}

class EmailAddressInputFormatter extends TextInputFormatter {
  const EmailAddressInputFormatter();

  static String normalize(String value) => value.replaceAll(RegExp(r'\s'), '');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = normalize(newValue.text);
    int mapOffset(int offset) {
      if (offset < 0) return offset;
      final sourceOffset = offset.clamp(0, newValue.text.length).toInt();
      return normalize(newValue.text.substring(0, sourceOffset)).length;
    }

    final selection = newValue.selection;
    return TextEditingValue(
      text: text,
      selection: TextSelection(
        baseOffset: mapOffset(selection.baseOffset),
        extentOffset: mapOffset(selection.extentOffset),
        affinity: selection.affinity,
        isDirectional: selection.isDirectional,
      ),
      composing: TextRange.empty,
    );
  }
}
