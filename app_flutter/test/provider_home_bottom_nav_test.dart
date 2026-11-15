import 'package:flowai/theme/provider_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/screens/provider/provider_home_bottom_nav.dart';

void main() {
  testWidgets('shows Radar, Point charge, Rede and Ajustes', (
    tester,
  ) async {
    var radarTaps = 0;
    var chargeTaps = 0;
    var networkTaps = 0;
    var settingsTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ProviderHomeBottomNav(
            selectedTab: 0,
            pointSelected: false,
            pointLoading: false,
            pointReady: true,
            pointConnected: true,
            pointError: null,
            pointMessage: 'Pronta para receber pagamentos',
            onRadarTap: () => radarTaps++,
            onPointChargeTap: () => chargeTaps++,
            onNetworkTap: () => networkTaps++,
            onSettingsTap: () => settingsTaps++,
          ),
        ),
      ),
    );

    expect(find.text('Radar'), findsOneWidget);
    expect(find.text('Cobrar'), findsOneWidget);
    expect(find.text('Rede'), findsOneWidget);
    expect(find.text('Ajustes'), findsOneWidget);
    expect(find.text('Carteira'), findsNothing);
    expect(find.text('Atividade'), findsNothing);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(
      tester
          .widget<Image>(find.byKey(const ValueKey('payment-machine-icon')))
          .width,
      29,
    );
    expect(tester.widget<Text>(find.text('Cobrar')).style!.fontSize, 10);
    expect(
      tester
          .widget<Material>(
            find.byKey(const ValueKey('point-charge-nav-button')),
          )
          .color,
      Colors.transparent,
    );

    await tester.tap(find.text('Radar'));
    await tester.tap(find.text('Cobrar'));
    await tester.tap(find.text('Rede'));
    await tester.tap(find.text('Ajustes'));

    expect(radarTaps, 1);
    expect(chargeTaps, 1);
    expect(networkTaps, 1);
    expect(settingsTaps, 1);
  });

  testWidgets('shows a warning marker when Point needs adjustment', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ProviderHomeBottomNav(
            selectedTab: 0,
            pointSelected: true,
            pointLoading: false,
            pointReady: false,
            pointConnected: true,
            pointError: null,
            pointMessage: 'Ative o PDV e reinicie a maquininha',
            onRadarTap: () {},
            onPointChargeTap: () {},
            onNetworkTap: () {},
            onSettingsTap: () {},
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.warning_rounded), findsOneWidget);
    expect(find.text('Cobrar'), findsOneWidget);
    expect(
      tester
          .widget<Material>(
            find.byKey(const ValueKey('point-charge-nav-button')),
          )
          .color,
      DriverColors.primary,
    );
    expect(tester.widget<Text>(find.text('Cobrar')).style!.color, Colors.white);
  });
}
