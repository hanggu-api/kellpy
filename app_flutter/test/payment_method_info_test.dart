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

    expect(find.text('Forma de pagamento'), findsOneWidget);
    expect(find.text('Dinheiro direto com motorista'), findsOneWidget);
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

  testWidgets('uses the machine image for Point payments', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PaymentMethodInfo(method: 'MERCADOPAGO_POINT')),
      ),
    );

    expect(find.textContaining('Maquininha Point'), findsOneWidget);
    expect(find.byKey(const ValueKey('payment-machine-icon')), findsOneWidget);
  });
}
