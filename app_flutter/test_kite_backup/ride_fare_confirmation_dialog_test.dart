import 'package:flowai/widgets/ride_fare_confirmation_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows fare confirmation as a full-screen modal', (tester) async {
    bool? result;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<bool>(
                  context: context,
                  useSafeArea: false,
                  builder: (_) => const RideFareConfirmationDialog(
                    baseFare: 'R\$ 8,00',
                    amount: 'R\$ 9,43',
                    cancellationFee: 'R\$ 1,43',
                    cardBalance: null,
                    balancesIncluded: true,
                  ),
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    expect(tester.getSize(dialog), const Size(360, 800));
    expect(find.text('Confirme o valor da corrida'), findsOneWidget);
    expect(find.text('R\$ 9,43'), findsOneWidget);

    await tester.tap(find.text('Confirmar valor'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
