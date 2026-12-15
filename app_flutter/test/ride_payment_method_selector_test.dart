import 'package:flowai/widgets/ride_payment_method_selector.dart';
import 'package:flowai/widgets/remote_asset_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const methods = [
    RidePaymentMethodOption(
      key: 'POINT_PIX',
      label: 'PIX',
      subtitle: 'Escolha na maquininha após embarcar',
      icon: Icons.pix_rounded,
      color: Color(0xFF008A4B),
      useMachineIcon: true,
      amountLabel: 'R\$ 13,90',
      detail: 'Tarifa fixa',
    ),
    RidePaymentMethodOption(
      key: 'POINT_DEBIT',
      label: 'Débito',
      subtitle: 'Escolha na maquininha após embarcar',
      icon: Icons.credit_card_rounded,
      color: Color(0xFF008A4B),
      useMachineIcon: true,
      amountLabel: 'R\$ 13,90',
      detail: 'Tarifa fixa',
    ),
    RidePaymentMethodOption(
      key: 'POINT_CREDIT',
      label: 'Crédito',
      subtitle: 'Escolha na maquininha após embarcar',
      icon: Icons.credit_card_rounded,
      color: Color(0xFF008A4B),
      useMachineIcon: true,
      amountLabel: 'R\$ 13,90',
      detail: 'Tarifa fixa',
    ),
    RidePaymentMethodOption(
      key: 'CASH',
      label: 'Dinheiro',
      subtitle: 'Direto com o motorista',
      icon: Icons.payments_rounded,
      color: Color(0xFF009EE3),
    ),
  ];

  testWidgets('shows Pix selected and opens full-width alternatives', (
    tester,
  ) async {
    String? selectedMethod;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: RidePaymentMethodSelector(
              selectedMethod: 'POINT_PIX',
              methods: methods,
              onChanged: (method) => selectedMethod = method,
            ),
          ),
        ),
      ),
    );

    expect(find.text('PIX'), findsOneWidget);
    expect(find.text('Escolha na maquininha após embarcar'), findsOneWidget);
    expect(find.text('Alterar'), findsOneWidget);
    final selectedIcon = tester.widget<RemoteAssetImage>(
      find.byKey(const ValueKey('selected-payment-icon')),
    );
    expect(selectedIcon.color, const Color(0xFF008A4B));
    expect(selectedIcon.assetPath, 'assets/icon/icone2/maquina.webp');
    final selectedCard = tester.widget<Container>(
      find.byKey(const ValueKey('selected-payment-card')),
    );
    expect((selectedCard.decoration! as BoxDecoration).color, Colors.white);
    expect(
      find.byKey(const ValueKey('payment-method-POINT_PIX')),
      findsNothing,
    );

    await tester.tap(find.text('Alterar'));
    await tester.pumpAndSettle();

    final sheet = find.byKey(const ValueKey('payment-method-sheet'));
    expect(tester.getSize(sheet).height, greaterThan(0));

    final pixOption = find.byKey(const ValueKey('payment-method-POINT_PIX'));
    final debitOption = find.byKey(
      const ValueKey('payment-method-POINT_DEBIT'),
    );
    final creditOption = find.byKey(
      const ValueKey('payment-method-POINT_CREDIT'),
    );
    final cashOption = find.byKey(const ValueKey('payment-method-CASH'));
    expect(pixOption, findsOneWidget);
    expect(debitOption, findsOneWidget);
    expect(creditOption, findsOneWidget);
    expect(cashOption, findsOneWidget);
    expect(tester.getSize(pixOption).width, greaterThan(300));
    expect(find.text('R\$ 13,90'), findsNWidgets(3));
    for (final key in ['POINT_PIX', 'POINT_DEBIT', 'POINT_CREDIT']) {
      final machineImage = tester.widget<RemoteAssetImage>(
        find.byKey(ValueKey('payment-machine-$key')),
      );
      expect(machineImage.color, Colors.black);
      expect(machineImage.assetPath, 'assets/icon/icone2/maquina.webp');
    }
    final pixSubtitle = tester.widget<Text>(
      find.descendant(
        of: pixOption,
        matching: find.text('Escolha na maquininha após embarcar'),
      ),
    );
    expect(pixSubtitle.style?.color, Colors.black);

    await tester.tap(creditOption);
    await tester.pumpAndSettle();
    expect(selectedMethod, 'POINT_CREDIT');
  });
}
