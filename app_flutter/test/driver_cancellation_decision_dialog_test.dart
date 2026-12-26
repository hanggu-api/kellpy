import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/driver_cancellation_decision_dialog.dart';

void main() {
  testWidgets('returns cancel when the passenger chooses to cancel', (
    tester,
  ) async {
    bool? result;
    final now = DateTime.utc(2026, 12, 19);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => DriverCancellationDecisionDialog(
                  retryAt: now.add(const Duration(seconds: 5)),
                  now: () => now,
                ),
              ).then((value) => result = value);
            },
            child: const Text('Abrir decisão'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir decisão'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar viagem'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
  });

  testWidgets('starts searching automatically when the five seconds end', (
    tester,
  ) async {
    bool? result;
    var now = DateTime.utc(2026, 12, 19);
    final retryAt = now.add(const Duration(seconds: 5));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => DriverCancellationDecisionDialog(
                  retryAt: retryAt,
                  now: () => now,
                ),
              ).then((value) => result = value);
            },
            child: const Text('Abrir decisão'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir decisão'));
    await tester.pumpAndSettle();
    expect(find.text('Busca automática em 5s'), findsOneWidget);

    now = retryAt;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(result, isTrue);
  });

  testWidgets('shows that the no-show fee remains due during requeue', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 19);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              showDialog<void>(
                context: context,
                builder: (_) => DriverCancellationDecisionDialog(
                  retryAt: now.add(const Duration(seconds: 5)),
                  title: 'Ausência registrada',
                  description:
                      'Você pode encerrar a viagem ou buscar outro motorista.',
                  pendingFeeCents: 4250,
                  now: () => now,
                ),
              );
            },
            child: const Text('Abrir decisão'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir decisão'));
    await tester.pumpAndSettle();

    expect(find.text('Ausência registrada'), findsOneWidget);
    expect(
      find.text(
        'A taxa de ausência de R\$ 42,50 continua pendente mesmo se você encerrar a viagem.',
      ),
      findsOneWidget,
    );
  });
}
