import 'package:flowai/theme/provider_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/screens/provider/provider_home_bottom_nav.dart';
import 'package:flowai/screens/provider/provider_profile_visuals.dart';

void main() {
  testWidgets('renders an Uber-style driver and vehicle card', (tester) async {
    var notificationTaps = 0;
    var profileTaps = 0;
    var photoTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              ProviderVehicleBanner(
                name: 'Anderson Silva',
                avatar: null,
                rating: '4.7',
                onNotifications: () => notificationTaps++,
                model: 'Honda Civic',
                color: 'Prata',
                plate: '3M53A2F',
                ready: true,
                onTap: () => profileTaps++,
                onChangePhoto: () => photoTaps++,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(ProviderSettingsHeader), findsNothing);
    expect(find.text('Anderson Silva'), findsOneWidget);
    expect(find.text('4.7'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('provider-vehicle-notifications-action')),
      findsOneWidget,
    );
    expect(find.text('Honda Civic • Prata'), findsOneWidget);
    expect(find.text('3M53A2F'), findsOneWidget);
    final vehicleImage = tester.widget<Image>(find.byType(Image));
    expect(vehicleImage.image, isA<AssetImage>());
    expect(
      (vehicleImage.image as AssetImage).assetName,
      'assets/icon/icone2/hatchback.webp',
    );
    expect(find.byType(CustomPaint), findsWidgets);

    final avatarEditBounds = tester.getRect(
      find.byKey(const ValueKey('provider-vehicle-avatar-edit')),
    );
    expect(avatarEditBounds.size, const Size(60, 60));
    await tester.tapAt(avatarEditBounds.bottomRight - const Offset(1, 1));
    expect(photoTaps, 1);
    expect(profileTaps, 0);

    await tester.tap(find.byType(ProviderVehicleBanner));

    expect(profileTaps, 1);
    await tester.tap(
      find.byKey(const ValueKey('provider-vehicle-notifications-action')),
    );
    expect(notificationTaps, 1);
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
