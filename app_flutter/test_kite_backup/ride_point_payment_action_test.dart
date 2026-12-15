import 'package:flowai/widgets/ride_point_payment_action.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows automatic Point dispatch while payment is pending', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RidePointPaymentAction(
            status: 'IN_PROGRESS',
            paymentMethod: 'MERCADOPAGO_POINT',
            paymentStatus: 'PENDING',
            pointTender: 'PIX',
            chargeSent: false,
            pointCashFallbackStatus: null,
            busy: false,
            onActivate: () {},
            onChangePaymentMethod: (_) {},
          ),
        ),
      ),
    );

    expect(
      find.text(
        'Pix selecionado. Enviando automaticamente para a maquininha Point.',
      ),
      findsOneWidget,
    );
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('confirms the order was sent without offering activation', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RidePointPaymentAction(
            status: 'IN_PROGRESS',
            paymentMethod: 'MERCADOPAGO_POINT',
            paymentStatus: 'PENDING',
            pointTender: 'PIX',
            chargeSent: true,
            pointCashFallbackStatus: null,
            busy: false,
            onActivate: () {},
            onChangePaymentMethod: (_) {},
          ),
        ),
      ),
    );

    expect(
      find.text(
        'Cobrança enviada à maquininha. Aguarde o pagamento do passageiro.',
      ),
      findsOneWidget,
    );
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('keeps a retry action only after a definitive failure', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RidePointPaymentAction(
            status: 'IN_PROGRESS',
            paymentMethod: 'MERCADOPAGO_POINT',
            paymentStatus: 'FAILED',
            pointTender: 'PIX',
            chargeSent: false,
            pointCashFallbackStatus: null,
            busy: false,
            onActivate: () {},
            onChangePaymentMethod: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('Tentar Pix novamente'), findsOneWidget);
  });

  testWidgets(
    'hides Point activation before start, after payment, or for cash',
    (tester) async {
      final cases = [
        ('ARRIVED', 'MERCADOPAGO_POINT', 'PENDING'),
        ('IN_PROGRESS', 'MERCADOPAGO_POINT', 'PAID'),
        ('IN_PROGRESS', 'CASH', 'PENDING'),
      ];

      for (final (status, method, paymentStatus) in cases) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RidePointPaymentAction(
                status: status,
                paymentMethod: method,
                paymentStatus: paymentStatus,
                pointTender: 'PIX',
                chargeSent: false,
                pointCashFallbackStatus: null,
                busy: false,
                onActivate: () {},
                onChangePaymentMethod: (_) {},
              ),
            ),
          ),
        );

        expect(
          find.byKey(const ValueKey('ride-point-payment-action')),
          findsNothing,
        );
      }
    },
  );

  testWidgets('waits for Point cancellation before allowing another switch', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RidePointPaymentAction(
            status: 'IN_PROGRESS',
            paymentMethod: 'MERCADOPAGO_POINT',
            paymentStatus: 'PENDING',
            pointTender: 'PIX',
            chargeSent: false,
            pointCashFallbackStatus: 'PROCESSING',
            busy: false,
            onActivate: () {},
            onChangePaymentMethod: (_) {},
          ),
        ),
      ),
    );

    expect(
      find.text(
        'Confirmando a cobrança Point antes de trocar o meio de pagamento.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ride-point-change-payment-method')),
      findsNothing,
    );
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('offers debit or cash as driver-selected payment methods', (
    tester,
  ) async {
    final selectedMethods = <RidePointPaymentChoice>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RidePointPaymentAction(
            status: 'IN_PROGRESS',
            paymentMethod: 'MERCADOPAGO_POINT',
            paymentStatus: 'PENDING',
            pointTender: 'PIX',
            chargeSent: true,
            pointCashFallbackStatus: null,
            busy: false,
            onActivate: () {},
            onChangePaymentMethod: selectedMethods.add,
          ),
        ),
      ),
    );

    await tester.tap(
      find.byKey(const ValueKey('ride-point-change-payment-method')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Trocar meio de pagamento'), findsNWidgets(2));
    expect(find.textContaining('O motorista escolhe'), findsOneWidget);
    expect(selectedMethods, isEmpty);

    await tester.tap(find.byKey(const ValueKey('ride-point-change-to-debit')));
    await tester.pumpAndSettle();

    expect(selectedMethods, [RidePointPaymentChoice.debit]);

    await tester.tap(
      find.byKey(const ValueKey('ride-point-change-payment-method')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ride-point-change-to-cash')));
    await tester.pumpAndSettle();

    expect(selectedMethods, [
      RidePointPaymentChoice.debit,
      RidePointPaymentChoice.cash,
    ]);
  });

  testWidgets(
    'keeps retry and payment switching available after a failed switch',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RidePointPaymentAction(
              status: 'IN_PROGRESS',
              paymentMethod: 'MERCADOPAGO_POINT',
              paymentStatus: 'FAILED',
              pointTender: 'PIX',
              chargeSent: false,
              pointCashFallbackStatus: 'DECLINED',
              busy: false,
              onActivate: () {},
              onChangePaymentMethod: (_) {},
            ),
          ),
        ),
      );

      expect(
        find.text(
          'A troca não foi concluída. O pagamento continua pela Point.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ride-point-change-payment-method')),
        findsOneWidget,
      );
      expect(find.text('Tentar Pix novamente'), findsOneWidget);
    },
  );
}
