import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/theme/app_appearance.dart';

void main() {
  testWidgets('SoftCard keeps ListTile ink visible without framework errors', (
    tester,
  ) async {
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SoftCard(
            child: ListTile(
              title: const Text('Configurações'),
              onTap: () => tapped = true,
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Configurações'));
    await tester.pump();

    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });
}
