import 'package:flowai/widgets/ride_point_passenger_instruction.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('instructs a passenger to pay at Point during an active ride', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RidePointPassengerInstruction(
            status: 'IN_PROGRESS',
            paymentMethod: 'MERCADOPAGO_POINT',
            paymentStatus: 'PENDING',
          ),
        ),
      ),
    );

    expect(
      find.text('Realize o pagamento na maquininha do motorista.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Se não puder pagar por essa opção, peça ao motorista para trocar o meio de pagamento.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('asks the passenger to request another method after a failure', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RidePointPassengerInstruction(
            status: 'IN_PROGRESS',
            paymentMethod: 'MERCADOPAGO_POINT',
            paymentStatus: 'FAILED',
          ),
        ),
      ),
    );

    expect(
      find.text('A cobrança não foi concluída na maquininha.'),
      findsOneWidget,
    );
    expect(find.textContaining('trocar o meio de pagamento'), findsOneWidget);
  });

  testWidgets('hides the Point instruction outside an unpaid active ride', (
    tester,
  ) async {
    for (final (status, paymentMethod, paymentStatus) in [
      ('ARRIVED', 'MERCADOPAGO_POINT', 'PENDING'),
      ('IN_PROGRESS', 'CASH', 'PENDING'),
      ('IN_PROGRESS', 'MERCADOPAGO_POINT', 'PAID'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RidePointPassengerInstruction(
              status: status,
              paymentMethod: paymentMethod,
              paymentStatus: paymentStatus,
            ),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey('ride-point-passenger-instruction')),
        findsNothing,
      );
    }
  });
}
