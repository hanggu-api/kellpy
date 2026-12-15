import 'package:flowai/widgets/app_splash_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows a retry action when startup fails', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SplashGate(
          bootstrap: () async {
            attempts++;
            if (attempts == 1) throw StateError('startup failed');
          },
          app: const Text('App pronto'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Não foi possível iniciar o aplicativo.'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsOneWidget);

    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('App pronto'), findsOneWidget);
  });
}
