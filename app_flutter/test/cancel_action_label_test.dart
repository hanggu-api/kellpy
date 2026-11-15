import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/theme/app_appearance.dart';

void main() {
  testWidgets('keeps cancellation action text red inside buttons', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppAppearance.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () {},
            child: const CancelActionLabel('Cancelar'),
          ),
        ),
      ),
    );

    final label = tester.widget<Text>(find.text('Cancelar'));
    expect(label.style?.color, AppAppearance.error);
  });

  testWidgets('allows white cancellation text on a red confirmation button', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppAppearance.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () {},
            child: const CancelActionLabel(
              'Cancelar corrida',
              color: Colors.white,
            ),
          ),
        ),
      ),
    );

    final label = tester.widget<Text>(find.text('Cancelar corrida'));
    expect(label.style?.color, Colors.white);

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.style?.backgroundColor?.resolve({}), AppAppearance.error);
  });
}
