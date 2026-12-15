import 'package:flowai/widgets/ride_payment_confirmation_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('confirms cash fare, received amount, and change', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RidePaymentConfirmationCard(
            fare: 8.92,
            paymentMethod: 'CASH',
            cashTendered: 10,
            changeDue: 1.08,
          ),
        ),
      ),
    );

    expect(find.text('Pagamento confirmado'), findsOneWidget);
    expect(find.text('Valor da corrida'), findsOneWidget);
    expect(find.text('R\$ 8,92'), findsOneWidget);
    expect(find.text('Forma de pagamento'), findsOneWidget);
    expect(find.text('Dinheiro'), findsOneWidget);
    expect(find.text('Dinheiro recebido'), findsOneWidget);
    expect(find.text('R\$ 10,00'), findsOneWidget);
    expect(find.text('Troco'), findsOneWidget);
    expect(find.text('R\$ 1,08'), findsOneWidget);
  });

  testWidgets('confirms paid amount for non-cash payments', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RidePaymentConfirmationCard(
            fare: 8.92,
            paymentMethod: 'MERCADOPAGO_CARD',
          ),
        ),
      ),
    );

    expect(find.text('Pagamento confirmado'), findsOneWidget);
    expect(find.text('Valor pago'), findsOneWidget);
    expect(find.text('R\$ 8,92'), findsOneWidget);
    expect(find.text('Cartão'), findsOneWidget);
    expect(find.text('Dinheiro recebido'), findsNothing);
    expect(find.text('Troco'), findsNothing);
  });

  testWidgets('does not invent cash receipt details when unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RidePaymentConfirmationCard(fare: 8.92, paymentMethod: 'CASH'),
        ),
      ),
    );

    expect(
      find.text('Detalhes do dinheiro recebido indisponíveis nesta sessão.'),
      findsOneWidget,
    );
    expect(find.text('Dinheiro recebido'), findsNothing);
    expect(find.text('Troco'), findsNothing);
  });
}
