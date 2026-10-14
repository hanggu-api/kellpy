import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/start_trip_pin_entry.dart';

void main() {
  testWidgets('requires a four-digit PIN before starting the trip', (
    tester,
  ) async {
    String? submittedPin;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartTripPinEntry(
            enabled: true,
            onSubmit: (pin) => submittedPin = pin,
          ),
        ),
      ),
    );

    final startButton = find.byKey(const Key('start-trip-pin-submit'));
    expect(tester.widget<FilledButton>(startButton).onPressed, isNull);

    await tester.enterText(
      find.byKey(const Key('start-trip-pin-field')),
      '1234',
    );
    await tester.pump();

    expect(tester.widget<FilledButton>(startButton).onPressed, isNotNull);
    await tester.tap(startButton);

    expect(submittedPin, '1234');
  });

  testWidgets('does not submit while the interaction is locked', (
    tester,
  ) async {
    String? submittedPin;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartTripPinEntry(
            enabled: false,
            onSubmit: (pin) => submittedPin = pin,
          ),
        ),
      ),
    );

    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('start-trip-pin-submit')))
          .onPressed,
      isNull,
    );
    expect(submittedPin, isNull);
  });

  testWidgets('lays out in the driver map card with the keyboard open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(432, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Status da corrida'),
                          const Text('Aguardando embarque'),
                          const SizedBox(height: 6),
                          StartTripPinEntry(enabled: true, onSubmit: (_) {}),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: SingleChildScrollView(
                  reverse: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: const [Text('Cancelar corrida')],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('start-trip-pin-field')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('start-trip-pin-field')),
      '1234',
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Aguardando embarque'), findsOneWidget);
  });
}
