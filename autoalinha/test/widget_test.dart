import 'dart:async';
import 'package:autoalinha/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:autoalinha/alignment_screen.dart';
import 'package:autoalinha/inclination_meter.dart';

void main() {
  testWidgets('Busca e invalida seleção ao editar', (tester) async {
    await tester.pumpWidget(const AlignmentApp());
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), 'onix');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chevrolet Onix 1.4').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    await tester.enterText(find.byType(TextField), 'outro');
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
  });

  testWidgets('Calibra, emite som e exige nova referência na etapa seguinte', (
    tester,
  ) async {
    final events = StreamController<AccelerometerEvent>.broadcast();
    final beeps = <bool>[];
    final filled = find.byType(FilledButton, skipOffstage: false);
    final calibrate = find.byType(OutlinedButton, skipOffstage: false);
    await tester.pumpWidget(
      MaterialApp(
        home: AlignmentProcessScreen(
          vehicle: vehicles.first,
          events: events.stream,
          beep: (success) async {
            beeps.add(success);
          },
        ),
      ),
    );
    expect(tester.widget<FilledButton>(filled).onPressed, isNull);
    for (var i = 0; i < 15; i++) {
      events.add(AccelerometerEvent(0, 9.81, 0));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.ensureVisible(calibrate);
    await tester.tap(calibrate);
    await tester.pump();
    events.add(AccelerometerEvent(0, 9.81, 0));
    await tester.pump();
    expect(beeps, [true]);
    expect(tester.widget<FilledButton>(filled).onPressed, isNotNull);
    await tester.ensureVisible(filled);
    await tester.tap(filled);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Etapa 2/3', skipOffstage: false),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(filled).onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
    unawaited(events.close());
  });

  testWidgets('Erro do sensor bloqueia avanço e oferece nova tentativa', (
    tester,
  ) async {
    final events = StreamController<AccelerometerEvent>.broadcast();
    final filled = find.byType(FilledButton, skipOffstage: false);
    await tester.pumpWidget(
      MaterialApp(
        home: AlignmentProcessScreen(
          vehicle: vehicles.first,
          events: events.stream,
          beep: (_) async {},
        ),
      ),
    );
    events.addError(StateError('sensor ausente'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.text('Acelerômetro indisponível. Tente novamente.'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(filled).onPressed, isNull);
    expect(find.text('Tentar sensor novamente'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    unawaited(events.close());
  });
}
