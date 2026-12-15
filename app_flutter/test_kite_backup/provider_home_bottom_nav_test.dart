import 'package:flowai/theme/provider_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/screens/provider/provider_home_bottom_nav.dart';
import 'package:flowai/screens/provider/provider_profile_visuals.dart';

void main() {
  testWidgets('renders the custom-drawn driver profile header and vehicle', (
    tester,
  ) async {
    var notificationTaps = 0;
    var refreshTaps = 0;
    var inviteTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              ProviderSettingsHeader(
                name: 'Motorista',
                avatar: null,
                onNotifications: () => notificationTaps++,
                onRefresh: () => refreshTaps++,
                onInvite: () => inviteTaps++,
              ),
              ProviderVehicleBanner(
                model: 'Polo',
                plate: 'AER32R4',
                ready: true,
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Ajustes do motorista'), findsOneWidget);
    expect(find.text('Configure sua conta e preferências'), findsOneWidget);
    expect(find.text('Perfil e veículo'), findsOneWidget);
    expect(find.text('Polo • AER32R4'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.byType(CustomPaint), findsWidgets);

    await tester.tap(
      find.byKey(const ValueKey('provider-settings-notifications-action')),
    );
    await tester.tap(
      find.byKey(const ValueKey('provider-settings-refresh-action')),
    );
    await tester.tap(
      find.byKey(const ValueKey('provider-settings-invite-action')),
    );

    expect(notificationTaps, 1);
    expect(refreshTaps, 1);
    expect(inviteTaps, 1);
  });

  testWidgets('shows driver destinations and routes taps to their screens', (
    tester,
  ) async {
    var homeTaps = 0;
    var chargeTaps = 0;
    var socialTaps = 0;
    var profileTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(
          appearance: AppAppearanceConfig.defaults('PROVIDER'),
        ),
        home: Scaffold(
          bottomNavigationBar: ProviderHomeBottomNav(
            selectedTab: 0,
            pointReady: true,
            onHomeTap: () => homeTaps++,
            onSocialTap: () => socialTaps++,
            onChargeTap: () => chargeTaps++,
            onProfileTap: () => profileTaps++,
          ),
        ),
      ),
    );

    expect(find.text('Início'), findsOneWidget);
    expect(find.text('Corridas'), findsNothing);
    expect(find.text('Ganhos'), findsNothing);
    expect(find.text('Rede'), findsOneWidget);
    expect(find.text('Cobrar'), findsOneWidget);
    expect(find.text('Perfil'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Rede')).dx,
      greaterThan(tester.getCenter(find.text('Perfil')).dx),
    );
    expect(find.byType(Image), findsNothing);
    for (final iconKey in [
      const ValueKey('provider-home-navigation-icon'),
      const ValueKey('provider-charge-navigation-icon'),
      const ValueKey('provider-profile-navigation-icon'),
      const ValueKey('provider-network-navigation-icon'),
    ]) {
      expect(find.byKey(iconKey), findsOneWidget);
      expect(
        find.byKey(iconKey).evaluate().single.widget,
        isA<ProviderProfileIcon>(),
      );
    }
    expect(
      find.byKey(const ValueKey('provider-charge-ready-indicator')),
      findsOneWidget,
    );
    expect(
      tester.getSize(
        find.byKey(const ValueKey('provider-charge-navigation-icon')),
      ),
      const Size(23, 23),
    );
    expect(
      tester.getSize(
        find.byKey(const ValueKey('provider-network-navigation-icon')),
      ),
      const Size(25, 25),
    );
    expect(
      tester.widget<Text>(find.text('Início')).style!.color,
      AppAppearance.providerPrimary,
    );
    expect(
      tester
          .widget<Transform>(
            find.byKey(const ValueKey('driver-navigation-scale-Início')),
          )
          .transform
          .storage[0],
      1.5,
    );
    expect(
      tester
          .widget<Transform>(
            find.byKey(const ValueKey('driver-navigation-scale-Cobrar')),
          )
          .transform
          .storage[0],
      0.8,
    );

    await tester.tap(find.text('Início'));
    await tester.tap(find.text('Rede'));
    await tester.tap(find.text('Cobrar'));
    await tester.tap(find.text('Perfil'));

    expect(homeTaps, 1);
    expect(socialTaps, 1);
    expect(chargeTaps, 1);
    expect(profileTaps, 1);
  });

  testWidgets('shows readiness indicator only when Point is ready', (
    tester,
  ) async {
    for (final pointReady in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: Scaffold(
            bottomNavigationBar: ProviderHomeBottomNav(
              selectedTab: 0,
              pointReady: pointReady,
              onHomeTap: () {},
              onSocialTap: () {},
              onChargeTap: () {},
              onProfileTap: () {},
            ),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey('provider-charge-ready-indicator')),
        pointReady ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('highlights selected destinations', (tester) async {
    for (final destination in [(0, 'Início'), (1, 'Cobrar'), (3, 'Perfil')]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: Scaffold(
            bottomNavigationBar: ProviderHomeBottomNav(
              selectedTab: destination.$1,
              pointReady: false,
              onHomeTap: () {},
              onSocialTap: () {},
              onChargeTap: () {},
              onProfileTap: () {},
            ),
          ),
        ),
      );

      expect(
        tester.widget<Text>(find.text(destination.$2)).style!.color,
        destination.$1 == 0
            ? AppAppearance.providerPrimary
            : const Color(0xFF4B1DFF),
      );
      expect(
        find.byKey(
          ValueKey('driver-navigation-selected-indicator-${destination.$2}'),
        ),
        findsOneWidget,
      );
    }
  });
}
