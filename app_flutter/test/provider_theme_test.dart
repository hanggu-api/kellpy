import 'dart:io';

import 'package:flowai/theme/app_appearance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('screen appearance primitives are defined in the central file', () {
    final patterns = {
      'literal colors': RegExp(r'Color\(\s*0x[0-9a-fA-F]{6,8}\s*\)'),
      'Material colors': RegExp(r'\bColors\.[A-Za-z0-9_]+'),
      'box shadows': RegExp(r'\bBoxShadow\s*\('),
      'button style constructors': RegExp(
        r'\b(?:TextButton|OutlinedButton|FilledButton|ElevatedButton|IconButton)\.styleFrom\s*\(',
      ),
      'font weights': RegExp(r'\bFontWeight\.(?:bold|normal|w[0-9]+)\b'),
      'font sizes': RegExp(r'\bfontSize\s*:\s*-?[0-9]+(?:\.[0-9]+)?'),
      'letter spacing': RegExp(r'\bletterSpacing\s*:\s*-?[0-9]+(?:\.[0-9]+)?'),
      'border radii': RegExp(
        r'\bBorderRadius\.(?:circular|all|only|vertical|horizontal)\([^)]*\b-?[0-9]+(?:\.[0-9]+)?',
      ),
    };
    final violations = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File ||
          !entity.path.endsWith('.dart') ||
          entity.path.endsWith('/theme/app_appearance.dart')) {
        continue;
      }
      final source = entity.readAsStringSync();
      for (final entry in patterns.entries) {
        if (entry.value.hasMatch(source)) {
          violations.add('${entry.key}: ${entity.path}');
        }
      }
    }

    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('appearance defaults read their values from the central token file', () {
    final passenger = AppAppearanceConfig.defaults('CLIENT');
    final provider = AppAppearanceConfig.defaults('PROVIDER');

    expect(passenger.primary, AppAppearance.primary);
    expect(provider.primary, AppAppearance.providerPrimary);
    expect(passenger.background, AppAppearance.background);
    expect(passenger.buttonRadius, AppAppearance.radiusButton);
    expect(passenger.cardRadius, AppAppearance.radiusCard);
    expect(passenger.buttonHeight, AppAppearance.buttonHeight);
  });

  test('shared brand theme applies the passenger button color', () {
    final theme = AppAppearance.buildTheme();

    expect(BrandColors.background, Colors.white);
    expect(BrandColors.ink, const Color(0xFF111111));
    expect(BrandColors.primary, const Color(0xFF6C06A3));
    expect(AppAppearance.deslizar, const Color(0xFF1F67E0));
    expect(theme.scaffoldBackgroundColor, Colors.white);
    expect(theme.colorScheme.primary, BrandColors.primary);
    expect(
      theme.filledButtonTheme.style?.backgroundColor?.resolve(const {}),
      BrandColors.primary,
    );
    expect(
      theme.elevatedButtonTheme.style?.backgroundColor?.resolve(const {}),
      BrandColors.primary,
    );
    expect(
      theme.outlinedButtonTheme.style?.foregroundColor?.resolve(const {}),
      BrandColors.primary,
    );
    expect(
      theme.textButtonTheme.style?.foregroundColor?.resolve(const {}),
      BrandColors.primary,
    );
    expect(
      theme.iconButtonTheme.style?.foregroundColor?.resolve(const {}),
      BrandColors.primary,
    );
    expect(
      theme.floatingActionButtonTheme.backgroundColor,
      BrandColors.primary,
    );
    expect(DriverColors.primary, Colors.black);
    expect(DriverColors.accent, AppAppearance.deslizar);
  });

  test('shared theme gives dialogs and sheets matching rounded corners', () {
    final theme = AppAppearance.buildTheme();

    expect(
      (theme.dialogTheme.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(AppAppearance.radiusDialog),
    );
    expect(
      (theme.bottomSheetTheme.shape! as RoundedRectangleBorder).borderRadius,
      const BorderRadius.vertical(
        top: Radius.circular(AppAppearance.radiusDialog),
      ),
    );
  });

  test('map tile styles are defined by the shared appearance config', () {
    expect(
      AppAppearance.mapboxStyle,
      'mapbox://styles/haxzie/cjxg35uth252i1cmu2r0gomx7',
    );
    expect(
      AppAppearance.mapFallbackTilesUrl,
      'https://a.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png',
    );
    expect(
      AppAppearance.mapboxTilesUrl('token'),
      contains('/styles/v1/haxzie/cjxg35uth252i1cmu2r0gomx7/tiles/'),
    );
  });

  test('map overlays use the shared origin and destination colors', () {
    expect(AppAppearance.primary, AppAppearance.destino);
    expect(AppAppearance.mapRouteColor, AppAppearance.origem);
    expect(AppAppearance.mapActiveRouteColor, AppAppearance.origem);
    expect(AppAppearance.mapRouteEndColor, AppAppearance.destino);
    expect(AppAppearance.mapRouteWidth, 5);
    expect(AppAppearance.mapActiveRouteWidth, 7);
    expect(AppAppearance.mapMarkerBackgroundColor, Colors.white);
    expect(AppAppearance.mapMarkerBorderColor, const Color(0xFF202124));
    expect(AppAppearance.mapMarkerSize, 28);
  });

  test('reusable visual tokens preserve shared component values', () {
    expect(AppAppearance.spacing8, 8);
    expect(AppAppearance.spacing16, 16);
    expect(AppAppearance.spacing24, 24);
    expect(AppAppearance.fontSizeMicro, 10);
    expect(AppAppearance.fontSizeCaptionSmall, 11);
    expect(AppAppearance.fontSizeCaption, 12);
    expect(AppAppearance.fontSizeSmall, 13);
    expect(AppAppearance.fontSizeBody, 14);
    expect(AppAppearance.fontSizeBodyCompact, 15);
    expect(AppAppearance.fontSizeBodyLarge, 16);
    expect(AppAppearance.fontSizeLarge, 17);
    expect(AppAppearance.fontSizeTitle, 18);
    expect(AppAppearance.fontSizeTitleLarge, 19);
    expect(AppAppearance.fontSizeHeading, 20);
    expect(AppAppearance.fontSizeDisplaySmall, 22);
    expect(AppAppearance.fontSizeDisplay, 24);
    expect(AppAppearance.radiusTight, 8);
    expect(AppAppearance.radiusSmall, 10);
    expect(AppAppearance.radiusMedium, 12);
    expect(AppAppearance.radiusButton, 14);
    expect(AppAppearance.radiusCardSmall, 16);
    expect(AppAppearance.radiusLarge, 18);
    expect(AppAppearance.radiusXLarge, 20);
    expect(AppAppearance.radiusCard, 22);
    expect(AppAppearance.radiusDialog, 24);
    expect(AppAppearance.radiusSheet, 28);
    expect(AppAppearance.radiusPill, 999);
    expect(AppAppearance.background, Colors.white);
    expect(AppAppearance.surfaceLow, Colors.white);
    expect(AppAppearance.surface, Colors.white);
    expect(AppAppearance.surfaceHigh, Colors.white);
    expect(AppAppearance.inputBackground, Colors.white);
    expect(AppAppearance.cardSurfaceSubtle, Colors.white);
    expect(AppAppearance.cardBorderSubtle, const Color(0xFFDCE5F4));
    expect(AppAppearance.placeInk, const Color(0xFF3F3F41));
    expect(AppAppearance.placeMuted, const Color(0xFF7A7676));
    expect(AppAppearance.rideStatusError, const Color(0xFFB42318));
  });

  test('role-specific button styles come from shared appearance', () {
    final search = AppAppearance.clientRideSearchButtonStyle();
    final foodOrder = AppAppearance.clientFoodOrderButtonStyle();
    final trackingChat = AppAppearance.clientTrackingChatButtonStyle();
    final cardPayment = AppAppearance.clientCardPaymentButtonStyle();
    final providerMissedPickup =
        AppAppearance.providerMissedPickupButtonStyle();

    expect(search.backgroundColor?.resolve(const {}), AppAppearance.primary);
    expect(
      search.minimumSize?.resolve(const {}),
      const Size(double.infinity, AppAppearance.clientRideSearchButtonHeight),
    );
    expect(
      search.backgroundColor?.resolve(const {WidgetState.disabled}),
      AppAppearance.clientRideSearchDisabled,
    );
    expect(
      foodOrder.minimumSize?.resolve(const {}),
      const Size(
        AppAppearance.clientFoodOrderButtonTarget,
        AppAppearance.clientFoodOrderButtonTarget,
      ),
    );
    expect(
      trackingChat.minimumSize?.resolve(const {}),
      const Size(double.infinity, AppAppearance.clientTrackingChatButtonHeight),
    );
    expect(
      cardPayment.minimumSize?.resolve(const {}),
      const Size(double.infinity, AppAppearance.clientCardPaymentButtonHeight),
    );
    expect(
      providerMissedPickup.minimumSize?.resolve(const {}),
      const Size(
        double.infinity,
        AppAppearance.providerMissedPickupButtonHeight,
      ),
    );
    expect(
      providerMissedPickup.foregroundColor?.resolve(const {}),
      AppAppearance.providerMissedPickupColor,
    );
  });

  testWidgets('scopes the driver identity without changing the base theme', (
    tester,
  ) async {
    Color? driverPrimary;
    Color? basePrimary;
    ProviderThemeTokens? driverTokens;
    ProviderThemeTokens? baseTokens;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: const ColorScheme.light(primary: Colors.black),
        ),
        home: Column(
          children: [
            ProviderTheme(
              child: Builder(
                builder: (context) {
                  driverPrimary = Theme.of(context).colorScheme.primary;
                  driverTokens = Theme.of(
                    context,
                  ).extension<ProviderThemeTokens>();
                  return const SizedBox();
                },
              ),
            ),
            Builder(
              builder: (context) {
                basePrimary = Theme.of(context).colorScheme.primary;
                baseTokens = Theme.of(context).extension<ProviderThemeTokens>();
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );

    expect(driverPrimary, DriverColors.primary);
    expect(driverTokens, isNotNull);
    expect(basePrimary, Colors.black);
    expect(baseTokens, isNull);
  });

  testWidgets('brand mark displays the full supplied Keep artwork', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: BrandMark())),
      ),
    );
    await tester.pumpAndSettle();

    final logo = tester.widget<Image>(find.byType(Image).first);
    expect(
      (logo.image as AssetImage).assetName,
      'assets/branding/killpy_full_logo.png',
    );
    expect(logo.fit, BoxFit.contain);
    expect(
      logo.semanticLabel,
      'Marca Keep com símbolos de transporte, compras e loja',
    );
    expect(find.text('Killpy'), findsNothing);
    expect(find.byIcon(Icons.directions_car_filled_rounded), findsNothing);
  });

  testWidgets('uses black accents on driver screens only', (tester) async {
    late ButtonStyle filledButtonStyle;
    late ButtonStyle elevatedButtonStyle;
    late ThemeData driverTheme;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(),
        home: ProviderTheme(
          child: Builder(
            builder: (context) {
              final theme = Theme.of(context);
              driverTheme = theme;
              filledButtonStyle = theme.filledButtonTheme.style!;
              elevatedButtonStyle = theme.elevatedButtonTheme.style!;
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    expect(driverTheme.colorScheme.primary, Colors.black);
    expect(driverTheme.scaffoldBackgroundColor, AppAppearance.background);
    expect(driverTheme.textTheme.bodyMedium?.fontFamily, 'Roboto');
    expect(driverTheme.iconTheme.color, AppAppearance.ink);
    expect(
      driverTheme.cardTheme.shape,
      AppAppearance.buildTheme().cardTheme.shape,
    );
    for (final style in [filledButtonStyle, elevatedButtonStyle]) {
      expect(style.foregroundColor?.resolve(const {}), Colors.white);
      expect(style.backgroundColor?.resolve(const {}), Colors.black);
    }
  });

  test('uses black accents in the driver social network only', () {
    final passengerTheme = AppAppearance.buildTheme();
    final socialTheme = DriverSocialAppearance.apply(passengerTheme);

    expect(socialTheme.colorScheme.primary, Colors.black);
    expect(passengerTheme.colorScheme.primary, AppAppearance.primary);
    expect(socialTheme.textTheme.bodyMedium?.fontFamily, 'Roboto');
    expect(socialTheme.cardTheme.shape, passengerTheme.cardTheme.shape);
    expect(DriverSocialAppearance.primary, Colors.black);
    expect(DriverSocialAppearance.secondary, AppAppearance.deslizar);
    expect(
      socialTheme.filledButtonTheme.style?.minimumSize?.resolve(const {}),
      const Size(0, AppAppearance.buttonHeight),
    );
  });
}
