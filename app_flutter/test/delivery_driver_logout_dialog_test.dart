import 'package:flowai/widgets/delivery_driver_logout_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('fills the screen and returns whether logout was confirmed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(432, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => FilledButton(
                onPressed: () async {
                  result = await showDialog<bool>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const DeliveryDriverLogoutDialog(),
                  );
                },
                child: const Text('Abrir confirmação'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir confirmação'));
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    expect(tester.getSize(dialog), const Size(432, 960));
    expect(
      find.text('Você será desconectado deste dispositivo.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    await tester.tap(find.text('Abrir confirmação'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sair'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
