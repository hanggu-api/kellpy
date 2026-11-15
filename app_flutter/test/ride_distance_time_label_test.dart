import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/ride_distance_time_label.dart';

void main() {
  testWidgets('shows route distance and time with their matching icons', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: RideDistanceTimeLabel(distanceKm: 2.1, minutes: 8),
      ),
    );

    expect(find.text('2,1 km'), findsOneWidget);
    expect(find.text('8 min'), findsOneWidget);
    expect(find.byIcon(Icons.place_outlined), findsOneWidget);
    expect(find.byIcon(Icons.access_time_rounded), findsOneWidget);
  });

  testWidgets('uses a larger font when configured for the route summary', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: RideDistanceTimeLabel(distanceKm: 4.2, minutes: 10, fontSize: 14),
      ),
    );

    final text = tester.widget<Text>(find.text('4,2 km'));
    expect(text.style?.fontSize, 14);
  });
}
