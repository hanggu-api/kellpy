import 'package:flowai/widgets/payment_method_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows cash payment as paid directly to the driver', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PaymentMethodInfo(method: 'CASH')),
      ),
    );

    expect(find.text('Dinheiro direto com motorista'), findsOneWidget);
    expect(find.text('Forma de pagamento'), findsNothing);
  });

  testWidgets('shows the card label for a legacy card payment', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PaymentMethodInfo(method: 'CARD')),
      ),
    );

    expect(find.text('Cartão'), findsOneWidget);
    expect(find.byKey(const ValueKey('payment-machine-icon')), findsNothing);
  });

  testWidgets('shows the selected Point tender with the machine image', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PaymentMethodInfo(
            method: 'MERCADOPAGO_POINT',
            pointTender: 'CREDIT',
          ),
        ),
      ),
    );

    expect(find.text('Crédito na maquininha Point'), findsOneWidget);
    expect(find.byKey(const ValueKey('payment-machine-icon')), findsOneWidget);
    expect(find.text('Forma de pagamento'), findsNothing);
    expect(
      find.text(
        'R\$ 0,50 da corrida vão para a plataforma, sem cobrança extra ao passageiro.',
      ),
      findsOneWidget,
    );
  });

  test('labels each Point tender explicitly', () {
    expect(
      PaymentMethodInfo.labelFor('MERCADOPAGO_POINT', pointTender: 'PIX'),
      'Pix na maquininha Point',
    );
    expect(
      PaymentMethodInfo.labelFor('MERCADOPAGO_POINT', pointTender: 'DEBIT'),
      'Débito na maquininha Point',
    );
  });

  test('uses compact payment names for the ride summary', () {
    expect(PaymentMethodInfo.compactLabelFor('CASH'), 'Dinheiro');
    expect(PaymentMethodInfo.compactLabelFor('MERCADOPAGO_CARD'), 'Cartão');
    expect(
      PaymentMethodInfo.compactLabelFor(
        'MERCADOPAGO_POINT',
        pointTender: 'PIX',
      ),
      'Pix',
    );
    expect(
      PaymentMethodInfo.compactLabelFor(
        'MERCADOPAGO_POINT',
        pointTender: 'DEBIT',
      ),
      'Cartão',
    );
  });
}
