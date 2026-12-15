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

  testWidgets('SoftCard uses provider surface and border on driver screens', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(
          appearance: AppAppearanceConfig.defaults('PROVIDER'),
        ),
        home: const ProviderTheme(
          child: Scaffold(
            body: SoftCard(child: SizedBox(width: 100, height: 40)),
          ),
        ),
      ),
    );

    final card = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(SoftCard),
            matching: find.byType(Container),
          )
          .first,
    );
    final decoration = card.decoration! as BoxDecoration;

    expect(decoration.color, AppAppearance.surface);
    expect(decoration.border!.top.color, AppAppearance.providerBorder);
    expect(
      Theme.of(tester.element(find.byType(SoftCard))).scaffoldBackgroundColor,
      AppAppearance.providerBackground,
    );
  });
}
