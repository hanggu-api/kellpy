import 'package:flowai/theme/provider_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/screens/provider/provider_home_bottom_nav.dart';

void main() {
  testWidgets('shows driver destinations and routes taps to their screens', (
    tester,
  ) async {
    var homeTaps = 0;
    var ridesTaps = 0;
    var earningsTaps = 0;
    var profileTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ProviderHomeBottomNav(
            selectedTab: 0,
            onHomeTap: () => homeTaps++,
            onRidesTap: () => ridesTaps++,
            onEarningsTap: () => earningsTaps++,
            onProfileTap: () => profileTaps++,
          ),
        ),
      ),
    );

    expect(find.text('Início'), findsOneWidget);
    expect(find.text('Corridas'), findsOneWidget);
    expect(find.text('Ganhos'), findsOneWidget);
    expect(find.text('Perfil'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Início')).style!.color,
      AppAppearance.paletteBlue,
    );

    await tester.tap(find.text('Início'));
    await tester.tap(find.text('Corridas'));
    await tester.tap(find.text('Ganhos'));
    await tester.tap(find.text('Perfil'));

    expect(homeTaps, 1);
    expect(ridesTaps, 1);
    expect(earningsTaps, 1);
    expect(profileTaps, 1);
  });

  testWidgets('highlights the selected destination after the tab reorder', (
    tester,
  ) async {
    for (final destination in [
      (0, 'Início'),
      (2, 'Corridas'),
      (1, 'Ganhos'),
      (3, 'Perfil'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: ProviderHomeBottomNav(
              selectedTab: destination.$1,
              onHomeTap: () {},
              onRidesTap: () {},
              onEarningsTap: () {},
              onProfileTap: () {},
            ),
          ),
        ),
      );

      expect(
        tester.widget<Text>(find.text(destination.$2)).style!.color,
        AppAppearance.paletteBlue,
      );
    }
  });
}
