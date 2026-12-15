import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/mercado_pago_card_form_html.dart';

void main() {
  test('keeps Mercado Pago secure fields compact in the card form', () {
    final html = mercadoPagoCardFormHtml(
      publicKey: 'test-public-key',
      mode: 'save',
    );

    expect(html, contains('flex: 0 0 48px'));
    expect(html, contains('height: 48px; min-height: 48px'));
    expect(html, contains("mp.fields.create('cardNumber'"));
    expect(html, contains("mp.fields.create('expirationDate'"));
    expect(html, contains("mp.fields.create('securityCode'"));
    expect(html, contains('cardholderName,'));
    expect(html, contains('identificationNumber,'));
  });

  test('accepts Mercado Pago test cardholder name APRO', () {
    final html = mercadoPagoCardFormHtml(
      publicKey: 'test-public-key',
      mode: 'save',
    );

    expect(html, contains('cardholderName.length < 3'));
    expect(html, isNot(contains(r'split(/\s+/).length < 2')));
  });

  test('asks only for the saved card CVV when paying a ride', () {
    final html = mercadoPagoCardFormHtml(
      publicKey: 'test-public-key',
      mode: 'pay',
      cardId: 'saved-card',
      paymentMethodId: 'visa',
    );

    expect(html, contains('Código de segurança do cartão'));
    expect(html, isNot(contains('saved-identification-number')));
    expect(html, isNot(contains('identificationNumber:')));
    expect(html, contains('newFields.hidden = !isSaving;'));
    expect(html, contains('savedFields.hidden = isSaving;'));
  });
}
