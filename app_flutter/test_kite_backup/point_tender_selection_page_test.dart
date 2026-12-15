import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flowai/widgets/app_ui/point_tender_selection_page.dart';

void main() {
  testWidgets('returns the tender confirmed by the customer', (tester) async {
    String? selectedTender;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                selectedTender = await showPointTenderSelectionPage(
                  context: context,
                );
              },
              child: const Text('Cobrar'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Cobrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cartão de crédito'));
    await tester.pumpAndSettle();

    expect(selectedTender, 'CREDIT');
  });
}
