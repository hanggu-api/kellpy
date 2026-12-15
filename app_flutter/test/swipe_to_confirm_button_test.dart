import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/swipe_to_confirm_button.dart';

void main() {
  testWidgets('a tap does not confirm the action', (tester) async {
    var confirmed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SwipeToConfirmButton(
            label: 'Deslize para aceitar',
            onConfirmed: () => confirmed = true,
          ),
        ),
      ),
    );

    await tester.tap(find.byType(SwipeToConfirmButton));
    await tester.pump();

    expect(confirmed, isFalse);
  });

  testWidgets('supports a yellow track and dark thumb for ride offers', (
    tester,
  ) async {
    const offerYellow = Color(0xFFFFE000);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SwipeToConfirmButton(
            label: 'Deslize para aceitar',
            idleTrackColor: offerYellow,
            idleThumbColor: Colors.black,
            onConfirmed: () {},
          ),
        ),
      ),
    );

    final track = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    final thumb = tester.widget<Container>(
      find.byKey(const Key('swipe-confirm-thumb')),
    );

    expect((track.decoration! as BoxDecoration).color, offerYellow);
    expect((thumb.decoration! as BoxDecoration).color, Colors.black);
  });

  testWidgets('shows white text on blue and turns red while swiping', (
    tester,
  ) async {
    const idleBlue = Color(0xFF4B67CA);
    const selectedRed = Color(0xFFFF3D65);
    const labelWhite = Colors.white;
    var confirmed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: SwipeToConfirmButton(
              label: 'Deslize para aceitar',
              idleTrackColor: idleBlue,
              idleThumbColor: Colors.black,
              selectedTrackColor: selectedRed,
              labelColor: labelWhite,
              onConfirmed: () => confirmed = true,
            ),
          ),
        ),
      ),
    );

    AnimatedContainer track() =>
        tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
    Text label() => tester.widget<Text>(find.text('Deslize para aceitar'));

    expect((track().decoration! as BoxDecoration).color, idleBlue);
    expect(label().style!.color, labelWhite);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('swipe-confirm-thumb'))),
    );
    await gesture.moveBy(const Offset(300, 0));
    await tester.pump();

    expect((track().decoration! as BoxDecoration).color, selectedRed);
    expect(label().style!.color, labelWhite);

    await gesture.up();
    await tester.pump();
    expect(confirmed, isTrue);
  });

  testWidgets('a complete drag confirms the action', (tester) async {
    var confirmed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: SwipeToConfirmButton(
              label: 'Deslize para aceitar',
              onConfirmed: () => confirmed = true,
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('swipe-confirm-thumb'))),
    );
    await gesture.moveBy(const Offset(240, 0));
    await gesture.up();
    await tester.pump();

    expect(confirmed, isTrue);
  });

  testWidgets('a short drag resets without confirming', (tester) async {
    var confirmed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: SwipeToConfirmButton(
              label: 'Deslize para aceitar',
              onConfirmed: () => confirmed = true,
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('swipe-confirm-thumb'))),
    );
    await gesture.moveBy(const Offset(40, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(confirmed, isFalse);
  });

  testWidgets('a drag starting outside the thumb does not confirm', (
    tester,
  ) async {
    var confirmed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: SwipeToConfirmButton(
              label: 'Deslize para aceitar',
              onConfirmed: () => confirmed = true,
            ),
          ),
        ),
      ),
    );

    final thumbRect = tester.getRect(
      find.byKey(const Key('swipe-confirm-thumb')),
    );
    final gesture = await tester.startGesture(
      Offset(thumbRect.right + 2, thumbRect.center.dy),
    );
    await gesture.moveBy(const Offset(240, 0));
    await gesture.up();
    await tester.pump();

    expect(confirmed, isFalse);
  });

  testWidgets('a sensor lock prevents confirmation and explains why', (
    tester,
  ) async {
    var confirmed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: SwipeToConfirmButton(
              label: 'Deslize para aceitar',
              enabled: false,
              disabledHint: 'Afaste o celular do sensor para liberar',
              onConfirmed: () => confirmed = true,
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('swipe-confirm-thumb'))),
    );
    await gesture.moveBy(const Offset(240, 0));
    await gesture.up();
    await tester.pump();

    expect(confirmed, isFalse);
    expect(
      find.text('Afaste o celular do sensor para liberar'),
      findsOneWidget,
    );
  });

  testWidgets('a sensor lock during a drag cancels the pending confirmation', (
    tester,
  ) async {
    var confirmed = false;

    Widget buildButton({required bool enabled}) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 320,
          child: SwipeToConfirmButton(
            label: 'Deslize para aceitar',
            enabled: enabled,
            disabledHint: 'Aguarde o celular estabilizar',
            onConfirmed: () => confirmed = true,
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildButton(enabled: true));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('swipe-confirm-thumb'))),
    );
    await gesture.moveBy(const Offset(240, 0));
    await tester.pump();
    await tester.pumpWidget(buildButton(enabled: false));
    await gesture.up();
    await tester.pump();

    expect(confirmed, isFalse);
  });
}
