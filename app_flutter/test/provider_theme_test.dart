import 'dart:io';

import 'package:flowai/theme/app_appearance.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/remote_asset_image.dart';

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

    expect(BrandColors.background, const Color(0xFFFFFFFF));
    expect(BrandColors.ink, const Color(0xFF111111));
    expect(BrandColors.primary, const Color(0xFF4B67CA));
    expect(AppAppearance.deslizar, const Color(0xFF4B67CA));
    expect(theme.scaffoldBackgroundColor, const Color(0xFFFFFFFF));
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
    expect(DriverColors.primary, AppAppearance.providerPrimary);
    expect(DriverColors.accent, AppAppearance.providerPrimary);
  });

  test('shared theme centers dialogs and keeps sheets square-cornered', () {
    final theme = AppAppearance.buildTheme();

    expect(
      (theme.dialogTheme.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
    );
    expect(theme.dialogTheme.alignment, Alignment.center);
    expect(
      theme.dialogTheme.insetPadding,
      const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    );
    expect(theme.dialogTheme.constraints, isNull);
    expect(
      (theme.bottomSheetTheme.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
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
    expect(AppAppearance.mapRouteWidth, 10);
    expect(AppAppearance.mapActiveRouteWidth, 7);
    expect(AppAppearance.mapMarkerBackgroundColor, AppAppearance.neutralGray);
    expect(AppAppearance.mapMarkerBorderColor, const Color(0xFF202124));
    expect(AppAppearance.mapMarkerSize, 28);
  });

  test('widget appearance tokens preserve exact screen primitives', () {
    expect(
      AppAppearance.rideRadarCameraFallbackBackground,
      const Color(0xFF17191F),
    );
    expect(AppAppearance.rideRadarCameraGuidanceScrim, const Color(0x99000000));
    expect(AppAppearance.rideRadarDirectionArcColor, const Color(0x6B000000));
    expect(AppAppearance.destinationBadgeAccent, const Color(0xFFEB1D36));
    expect(AppAppearance.destinationFareSurface, const Color(0x1AEB1D36));
    expect(AppAppearance.storeOpenIndicatorColor, const Color(0xFF1DB56A));
    expect(AppAppearance.storeClosedIndicatorColor, const Color(0xFFE53935));
    expect(
      AppAppearance.destinationFilterSelectedBackground,
      const Color(0xFFEAF0FF),
    );
    expect(AppAppearance.destinationFilterBorder, const Color(0xFFD5D9E2));
    expect(AppAppearance.destinationSearchInputBorder, const Color(0xFFB6C5E5));
    expect(
      AppAppearance.nativeDriverGpsSyncWaitingColor,
      const Color(0xFF8A6500),
    );
    expect(
      AppAppearance.nativeDriverGpsSyncConfirmedColor,
      const Color(0xFF18794E),
    );
    expect(
      AppAppearance.nativeDriverGpsSyncFailureColor,
      const Color(0xFFB3261E),
    );
    expect(
      AppAppearance.nativeDriverGpsSyncPanelBackground,
      const Color(0xF5FFFFFF),
    );
    expect(AppAppearance.nativeDriverGpsSyncPanelText, const Color(0xFF202124));
    expect(
      AppAppearance.nativeDriverGpsSyncPanelShadow,
      const BoxShadow(
        color: Color(0x33000000),
        blurRadius: 8,
        offset: Offset(0, 3),
      ),
    );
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
    expect(AppAppearance.background, const Color(0xFFFFFFFF));
    expect(AppAppearance.neutralCanvas, const Color(0xFFFFFFFF));
    expect(AppAppearance.surfaceLow, AppAppearance.background);
    expect(AppAppearance.surface, const Color(0xFFFFFFFF));
    expect(AppAppearance.neutralGray, const Color(0xFFFFFFFF));
    expect(AppAppearance.neutralSurface, const Color(0xFFFFFFFF));
    expect(AppAppearance.surfaceHigh, AppAppearance.surface);
    expect(AppAppearance.inputBackground, AppAppearance.surface);
    expect(AppAppearance.cardSurfaceSubtle, AppAppearance.background);
    expect(AppAppearance.cardBorderSubtle, AppAppearance.neutralGray);
    expect(AppAppearance.placeInk, const Color(0xFF3F3F41));
    expect(AppAppearance.placeMuted, const Color(0xFF7A7676));
    expect(AppAppearance.rideStatusError, AppAppearance.appRed);
    expect(AppAppearance.error, AppAppearance.appRed);
    expect(AppAppearance.colorFFDC2626, AppAppearance.appRed);
    expect(AppAppearance.colorFFEE3038, AppAppearance.appRed);
    expect(AppAppearance.deliveryDeclineBorder, AppAppearance.appRed);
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

  test('provider appearance keeps the shared brand primary', () {
    final remoteAppearance = AppAppearanceConfig.defaults(
      'PROVIDER',
    ).withPrimary(Colors.black);
    final theme = AppAppearance.applyDriverTheme(
      AppAppearance.buildTheme(appearance: remoteAppearance),
    );

    expect(theme.colorScheme.primary, AppAppearance.providerPrimary);
    expect(
      theme.extension<AppAppearanceTokens>()?.appearance.primary,
      AppAppearance.providerPrimary,
    );
    expect(
      theme.extension<ProviderThemeTokens>()?.primary,
      AppAppearance.providerPrimary,
    );
  });

  testWidgets('brand mark displays the full supplied Keep artwork', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: BrandMark())),
      ),
    );
    await tester.pump();

    final logo = tester.widget<RemoteAssetImage>(find.byType(RemoteAssetImage));
    expect(logo.assetPath, 'assets/branding/killpy_full_logo.webp');
    expect(logo.width, 340);
    expect(logo.height, 320);
    expect(logo.fit, BoxFit.contain);
    expect(
      logo.semanticLabel,
      'Marca Keep com símbolos de transporte, compras e loja',
    );
    expect(
      (await rootBundle.load(logo.assetPath)).lengthInBytes,
      greaterThan(0),
    );
    expect(find.text('Killpy'), findsNothing);
    expect(find.byIcon(Icons.directions_car_filled_rounded), findsNothing);
  });

  testWidgets('uses shared brand accents on provider screens', (tester) async {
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

    expect(driverTheme.colorScheme.primary, AppAppearance.providerPrimary);
    expect(
      driverTheme.scaffoldBackgroundColor,
      AppAppearance.providerBackground,
    );
    expect(driverTheme.textTheme.bodyMedium?.fontFamily, 'Roboto');
    expect(driverTheme.iconTheme.color, AppAppearance.ink);
    expect(
      driverTheme.cardTheme.shape,
      AppAppearance.buildTheme().cardTheme.shape,
    );
    for (final style in [filledButtonStyle, elevatedButtonStyle]) {
      expect(
        style.foregroundColor?.resolve(const {}),
        AppAppearance.paletteWhite,
      );
      expect(
        style.backgroundColor?.resolve(const {}),
        AppAppearance.providerPrimary,
      );
    }
  });

  test('uses shared brand accents in conversations', () {
    final passengerTheme = AppAppearance.buildTheme();
    final conversationTheme = ConversationAppearance.apply(passengerTheme);

    expect(conversationTheme.colorScheme.primary, AppAppearance.primary);
    expect(passengerTheme.colorScheme.primary, AppAppearance.primary);
    expect(conversationTheme.textTheme.bodyMedium?.fontFamily, 'Roboto');
    expect(conversationTheme.cardTheme.shape, passengerTheme.cardTheme.shape);
    expect(ConversationAppearance.primary, AppAppearance.primary);
    expect(
      conversationTheme.filledButtonTheme.style?.minimumSize?.resolve(const {}),
      const Size(48, AppAppearance.buttonHeight),
    );
  });
}
