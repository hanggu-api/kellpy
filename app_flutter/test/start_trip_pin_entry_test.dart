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
    final button = tester.widget<FilledButton>(startButton);
    expect(button.style!.foregroundColor!.resolve({}), Colors.white);
    expect(button.style!.minimumSize!.resolve({}), const Size(132, 60));
    expect(tester.widget<Text>(find.text('Iniciar')).maxLines, 1);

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

  testWidgets(
    'keeps the PIN field above the keyboard in the driver map panel',
    (tester) async {
      tester.view.physicalSize = const Size(432, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: Colors.blueGrey)),
                Builder(
                  builder: (context) {
                    final keyboardInset = MediaQuery.viewInsetsOf(
                      context,
                    ).bottom;
                    final availablePanelHeight =
                        (MediaQuery.sizeOf(context).height - keyboardInset - 32)
                            .clamp(0.0, double.infinity)
                            .toDouble();
                    return Positioned(
                      left: 16,
                      right: 16,
                      bottom: keyboardInset + 16,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: availablePanelHeight * .62,
                        ),
                        child: SingleChildScrollView(
                          reverse: true,
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('Status da corrida'),
                                  const Text('Aguardando embarque'),
                                  const SizedBox(height: 6),
                                  StartTripPinEntry(
                                    enabled: true,
                                    onSubmit: (_) {},
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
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
      final keyboardTop =
          tester.view.physicalSize.height -
          tester.view.viewInsets.bottom / tester.view.devicePixelRatio;
      expect(
        tester.getRect(find.byKey(const Key('start-trip-pin-field'))).bottom,
        lessThanOrEqualTo(keyboardTop),
      );
      expect(
        tester.getRect(find.byKey(const Key('start-trip-pin-submit'))).bottom,
        lessThanOrEqualTo(keyboardTop),
      );
    },
  );

  testWidgets('keeps the arrived trip card above the keyboard', (tester) async {
    tester.view.physicalSize = const Size(432, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              Builder(
                builder: (context) {
                  final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
                  return Positioned(
                    left: 0,
                    top: 0,
                    right: 0,
                    bottom: keyboardInset,
                    child: Material(
                      child: SafeArea(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(12),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('Aguardando embarque'),
                                  const SizedBox(height: 420),
                                  StartTripPinEntry(
                                    enabled: true,
                                    onSubmit: (_) {},
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );

    await tester.showKeyboard(find.byKey(const Key('start-trip-pin-field')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();

    final keyboardTop =
        tester.view.physicalSize.height -
        tester.view.viewInsets.bottom / tester.view.devicePixelRatio;
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.text('Aguardando embarque')).bottom,
      lessThan(keyboardTop),
    );
    expect(
      tester.getRect(find.byKey(const Key('start-trip-pin-field'))).bottom,
      lessThanOrEqualTo(keyboardTop),
    );
  });
}
