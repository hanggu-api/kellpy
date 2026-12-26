import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/remote_asset_image.dart';

class AppAppearanceConfig {
  const AppAppearanceConfig({
    required this.audience,
    required this.primary,
    required this.background,
    required this.surface,
    required this.text,
    required this.muted,
    required this.border,
    required this.buttonRadius,
    required this.cardRadius,
    required this.inputRadius,
    required this.buttonHeight,
  });

  final String audience;
  final Color primary;
  final Color background;
  final Color surface;
  final Color text;
  final Color muted;
  final Color border;
  final double buttonRadius;
  final double cardRadius;
  final double inputRadius;
  final double buttonHeight;

  static AppAppearanceConfig defaults(String audience) {
    if (audience != 'CLIENT' && audience != 'PROVIDER') {
      throw ArgumentError.value(audience, 'audience', 'Audiência inválida');
    }
    final isProvider = audience == 'PROVIDER';
    return AppAppearanceConfig(
      audience: audience,
      primary: isProvider
          ? AppAppearance.providerPrimary
          : AppAppearance.primary,
      background: isProvider
          ? AppAppearance.providerBackground
          : AppAppearance.background,
      surface: AppAppearance.surface,
      text: AppAppearance.ink,
      muted: isProvider ? AppAppearance.providerMuted : AppAppearance.muted,
      border: isProvider
          ? AppAppearance.providerBorder
          : AppAppearance.inputBorder,
      buttonRadius: AppAppearance.radiusButton,
      cardRadius: AppAppearance.radiusCard,
      inputRadius: AppAppearance.radiusInput,
      buttonHeight: AppAppearance.buttonHeight,
    );
  }

  factory AppAppearanceConfig.fromJson(Map<String, dynamic> json) {
    final audience = json['audience'];
    if (audience != 'CLIENT' && audience != 'PROVIDER') {
      throw const FormatException('Audiência de aparência inválida.');
    }
    double readNumber(String key, double min, double max) {
      final value = json[key];
      if (value is! num || !value.isFinite || value < min || value > max) {
        throw FormatException('Valor de aparência inválido: $key.');
      }
      return value.toDouble();
    }

    return AppAppearanceConfig(
      audience: audience as String,
      primary: _parseColor(json['primary'], 'primary'),
      background: _parseColor(json['background'], 'background'),
      surface: _parseColor(json['surface'], 'surface'),
      text: _parseColor(json['text'], 'text'),
      muted: _parseColor(json['muted'], 'muted'),
      border: _parseColor(json['border'], 'border'),
      buttonRadius: readNumber('buttonRadius', 0, 32),
      cardRadius: readNumber('cardRadius', 0, 40),
      inputRadius: readNumber('inputRadius', 0, 32),
      buttonHeight: readNumber('buttonHeight', 40, 80),
    );
  }

  AppAppearanceConfig withPrimary(Color value) => AppAppearanceConfig(
    audience: audience,
    primary: value,
    background: background,
    surface: surface,
    text: text,
    muted: muted,
    border: border,
    buttonRadius: buttonRadius,
    cardRadius: cardRadius,
    inputRadius: inputRadius,
    buttonHeight: buttonHeight,
  );

  Map<String, Object> toJson() => {
    'audience': audience,
    'primary': _hex(primary),
    'background': _hex(background),
    'surface': _hex(surface),
    'text': _hex(text),
    'muted': _hex(muted),
    'border': _hex(border),
    'buttonRadius': buttonRadius,
    'cardRadius': cardRadius,
    'inputRadius': inputRadius,
    'buttonHeight': buttonHeight,
  };

  static Color _parseColor(Object? value, String key) {
    if (value is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
      throw FormatException('Cor de aparência inválida: $key.');
    }
    return _color(value);
  }

  static Color _color(String hex) =>
      Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

  static String _hex(Color color) =>
      '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
}

/// Central visual configuration for the Flutter app on Android, iOS, and Web.
///
/// Edit this file to change shared colors, typography, shapes, component
/// themes, system bars, map tiles, or map overlays. ConversationAppearance
/// below holds shared conversation tokens. Platform-specific splash
/// screens and launcher icons remain in their native asset/configuration files.
abstract final class AppAppearance {
  static const pageGutterPhysicalPixels = 2.0;

  static double pageGutter(BuildContext context) =>
      pageGutterPhysicalPixels / MediaQuery.devicePixelRatioOf(context);

  static const neutralGray = Color(0xFFFFFFFF);
  static const neutralSurface = Color(0xFFFFFFFF);
  static const neutralCanvas = Color(0xFFFFFFFF);
  static const background = Color(0xFFFFFFFF);
  static const surfaceLow = background;
  static const surface = neutralSurface;
  static const surfaceHigh = neutralSurface;
  static const inputBackground = neutralSurface;
  static const inputBorder = neutralGray;
  static const ink = Color(0xFF111111);
  static const inkDim = Color(0xFF5F6368);
  static const muted = Color(0xFF6B6B6B);
  static const primary = destino;
  static const foodPrimary = Color(0xFF4B67CA);
  static const foodPrimarySurface = Color(0xFFF0F5FF);
  static const providerPrimary = Color(0xFF1A3B8B);
  static const providerBackground = Color(0xFFF5F7FD);
  static const providerMuted = Color(0xFF6B6B6B);
  static const providerBorder = Color(0xFFE0E0E0);
  static const primaryDim = neutralSurface;
  static const secondary = Color(0xFF6B6B6B);
  static const accent = Color(0xFF1A1A1A);
  static const socialGoogle = Color(0xFF4285F4);
  static const socialApple = Color(0xFF1D1B2A);
  static const appRed = Color(0xFFFF3D65);
  static const error = appRed;
  static const errorSurface = Color(0xFFFDECEC);
  static const positive = Color(0xFF1C7C54);
  static const positiveSurface = Color(0xFFEAF7F1);
  static const warning = Color(0xFFB86D00);
  static const warningSurface = Color(0xFFFFF4E5);
  static const deslizar = Color(0xFF4B67CA);
  static const origem = appRed;
  static const destino = Color(0xFF4B67CA);
  static const paletteAmber = Colors.amber;
  static const paletteBlack = Colors.black;
  static const materialBlue = Colors.blue;
  static const paletteBlack12 = Colors.black12;
  static const paletteBlack26 = Colors.black26;
  static const paletteBlack38 = Colors.black38;
  static const paletteBlack45 = Colors.black45;
  static const paletteBlack54 = Colors.black54;
  static const paletteBlack87 = Colors.black87;
  static const paletteBlue = destino;
  static const paletteDeepOrange = Colors.deepOrange;
  static const paletteGreen = Colors.green;
  static const paletteGrey = Colors.grey;
  static const paletteOrange = Colors.orange;
  static const palettePink = Colors.pink;
  static const paletteRed = appRed;
  static const paletteRedAccent = appRed;
  static const materialRed = Colors.red;
  static const paletteTransparent = Colors.transparent;
  static const paletteWhite = Colors.white;
  static const paletteWhite38 = Colors.white38;
  static const paletteWhite70 = Colors.white70;
  static const colorFFFFF0F0 = Color(0XFFFFF0F0);
  static const colorFF168A4A = Color(0XFF168A4A);
  static const colorFF9AA3B2 = Color(0XFF9AA3B2);
  static const color140B1C30 = Color(0X140B1C30);
  static const colorFF19A66A = Color(0XFF19A66A);
  static const colorFFF3EDF8 = neutralSurface;
  static const colorFF7E22CE = destino;
  static const colorFF71677A = Color(0XFF71677A);
  static const colorFFE8DAFF = neutralSurface;
  static const colorFFE8F1FF = Color(0XFFE8F1FF);
  static const colorFF9A929F = Color(0XFF9A929F);
  static const colorFFE9E2F0 = neutralSurface;
  static const colorFF2456C5 = destino;
  static const colorFFF0E3FF = neutralSurface;
  static const colorFFEBDDFF = neutralSurface;
  static const colorFF17803D = Color(0XFF17803D);
  static const colorFFEA9B20 = Color(0XFFEA9B20);
  static const colorFFE1E9FF = Color(0XFFE1E9FF);
  static const colorFFDC2626 = appRed;
  static const colorFF241533 = Color(0XFF241533);
  static const colorFFB96800 = Color(0XFFB96800);
  static const colorFFEDEDED = Color(0XFFEDEDED);
  static const colorFF73D89F = Color(0XFF73D89F);
  static const colorFFFFEBD8 = Color(0XFFFFEBD8);
  static const colorFF16834F = Color(0XFF16834F);
  static const colorFFB45309 = Color(0XFFB45309);
  static const colorFFF8F8F8 = neutralCanvas;
  static const colorFF6B7280 = Color(0XFF6B7280);
  static const colorFF188453 = Color(0XFF188453);
  static const colorFF4A08A8 = destino;
  static const colorFFE1F4E7 = Color(0XFFE1F4E7);
  static const colorFFEFE1FF = neutralSurface;
  static const colorFF300078 = destino;
  static const colorFFFAFAFA = background;
  static const colorFFEE3038 = appRed;
  static const colorFFF0E8FF = neutralSurface;
  static const color10000000 = Color(0X10000000);
  static const colorFF201A25 = Color(0XFF201A25);
  static const colorFFFAF8FC = background;
  static const colorFFE8E1ED = neutralGray;
  static const colorFF1DB56A = Color(0XFF1DB56A);
  static const colorFFE4F8E9 = Color(0XFFE4F8E9);
  static const colorFF11663B = Color(0XFF11663B);
  static const colorDFFFFFFF = Color(0XDFFFFFFF);
  static const colorFFEDE4FF = neutralSurface;
  static const colorFF2585F5 = Color(0XFF2585F5);
  static const colorFFF0EDF4 = neutralSurface;
  static const colorFF3B3442 = Color(0XFF3B3442);
  static const colorFFEAE6EF = neutralSurface;
  static const colorFF6D6574 = Color(0XFF6D6574);
  static const colorFF9EA3A8 = Color(0XFF9EA3A8);
  static const colorFFEDE0FF = neutralSurface;
  static const colorFF73777C = Color(0XFF73777C);
  static const colorFF252525 = Color(0XFF252525);
  static const colorFFE87722 = Color(0XFFE87722);
  static const colorFF251D2E = Color(0XFF251D2E);
  static const colorFF6F6878 = Color(0XFF6F6878);
  static const colorFF2364AA = Color(0XFF2364AA);
  static const color1A000000 = Color(0X1A000000);
  static const colorFFE9E9E9 = Color(0XFFE9E9E9);
  static const colorFFD9DEE7 = Color(0XFFD9DEE7);
  static const colorFFE0B323 = Color(0XFFE0B323);
  static const colorFFD66A91 = Color(0XFFD66A91);
  static const colorFF30283A = Color(0XFF30283A);
  static const colorFF1E5AA8 = Color(0XFF1E5AA8);
  static const colorFFF2F2F2 = neutralSurface;
  static const colorFF8D6E55 = Color(0XFF8D6E55);
  static const colorFFB7DCCF = Color(0XFFB7DCCF);
  static const colorFFF8F7FC = neutralCanvas;
  static const colorFF23834A = Color(0XFF23834A);
  static const colorFFE9E5EF = neutralSurface;
  static const colorFFF2F6F0 = Color(0XFFF2F6F0);
  static const colorFFE9E8E9 = Color(0XFFE9E8E9);
  static const colorFF5B21B6 = destino;
  static const colorFFECE4FF = neutralSurface;
  static const colorFFD1D5DB = Color(0XFFD1D5DB);
  static const colorFF7446A8 = destino;
  static const colorFFE6E8F0 = Color(0XFFE6E8F0);
  static const colorFF1D1D1D = Color(0XFF1D1D1D);
  static const colorFFB8B8B8 = Color(0XFFB8B8B8);
  static const colorFF3A3A3A = Color(0XFF3A3A3A);
  static const colorFFF5F5F5 = Color(0XFFF5F5F5);
  static const colorFFFAF5FF = neutralSurface;
  static const colorFF333333 = Color(0XFF333333);
  static const colorFF444444 = Color(0XFF444444);
  static const colorFF555555 = Color(0XFF555555);
  static const color100B1C30 = Color(0X100B1C30);
  static const colorFFC9A3D9 = neutralGray;
  static const colorFF262626 = Color(0XFF262626);
  static const colorFFEFEFEF = Color(0XFFEFEFEF);
  static const colorFFF0F0F0 = Color(0XFFF0F0F0);
  static const colorFFF3F3F3 = Color(0XFFF3F3F3);
  static const colorFF737373 = Color(0XFF737373);
  static const colorFF0095F6 = Color(0XFF0095F6);
  static const colorFF9BB9E8 = Color(0XFF9BB9E8);
  static const colorFFE8EAF1 = Color(0XFFE8EAF1);
  static const colorB8000000 = Color(0XB8000000);
  static const colorFFD7CCC8 = Color(0XFFD7CCC8);
  static const colorFF1976D2 = Color(0XFF1976D2);
  static const colorFF6D1A2D = Color(0XFF6D1A2D);
  static const colorFF808080 = Color(0XFF808080);
  static const colorFF795548 = Color(0XFF795548);
  static const colorFFF57C00 = Color(0XFFF57C00);
  static const colorFFEC407A = Color(0XFFEC407A);
  static const colorFF7B1FA2 = Color(0XFF7B1FA2);
  static const colorFFFFC107 = Color(0XFFFFC107);
  static const colorFFB8860B = Color(0XFFB8860B);
  static const colorFFC0C0C0 = Color(0XFFC0C0C0);
  static const colorFF352900 = Color(0XFF352900);
  static const colorFFE5E1EA = Color(0XFFE5E1EA);
  static const colorFF493800 = Color(0XFF493800);
  static const colorFF4A4A4A = Color(0XFF4A4A4A);
  static const colorFF4A5568 = Color(0XFF4A5568);
  static const colorFF6956A5 = destino;
  static const colorFF168A65 = Color(0XFF168A65);
  static const colorFFE15B45 = appRed;
  static const colorFFE07824 = Color(0XFFE07824);
  static const colorFFAE6486 = Color(0XFFAE6486);
  static const color00000000 = Color(0X00000000);
  static const colorFF321071 = destino;
  static const colorFFE9EAEC = Color(0XFFE9EAEC);
  static const colorFFC13584 = Color(0XFFC13584);
  static const colorFF1877F2 = Color(0XFF1877F2);
  static const colorFFE4E7EC = Color(0XFFE4E7EC);
  static const colorFFEA1D2C = appRed;
  static const colorFFE0A100 = Color(0XFFE0A100);
  static const colorFFBDBDBD = Color(0XFFBDBDBD);
  static const color246426D6 = Color(0X244B67CA);
  static const color00F97316 = Color(0X00F97316);
  static const colorFFFFFDFC = Color(0XFFFFFDFC);
  static const color30F97316 = Color(0X30F97316);
  static const colorFFFFF3E9 = Color(0XFFFFF3E9);
  static const colorFFF2ECFF = neutralSurface;
  static const color006426D6 = Color(0X004B67CA);
  static const colorFFE8E8E8 = Color(0XFFE8E8E8);
  static const color18000000 = Color(0X18000000);
  static const colorFFF2EAF8 = neutralSurface;
  static const colorFF6B3FA0 = destino;
  static const colorFFFFB400 = Color(0XFFFFB400);
  static const colorFFF6F7F9 = Color(0XFFF6F7F9);
  static const colorFF7200A8 = destino;
  static const colorFF211A2B = Color(0XFF211A2B);
  static const colorFFE7E3EB = Color(0XFFE7E3EB);
  static const colorFF777180 = Color(0XFF777180);
  static const colorFFF3EFF7 = neutralSurface;
  static const colorFF25D366 = Color(0XFF25D366);
  static const colorFFF5F6F8 = Color(0XFFF5F6F8);
  static const colorFFE3E5E8 = Color(0XFFE3E5E8);
  static const colorFF424040 = Color(0XFF424040);
  static const colorFFEAF2FF = Color(0XFFEAF2FF);
  static const colorFF2457A7 = Color(0XFF2457A7);
  static const colorFF173B73 = Color(0XFF173B73);
  static const colorBFFFFFFF = Color(0XBFFFFFFF);
  static const colorFF8A4B08 = Color(0XFF8A4B08);
  static const color00FFFFFF = Color(0X00FFFFFF);
  static const color33000000 = Color(0X33000000);
  static const color44000000 = Color(0X44000000);
  static const color55000000 = Color(0X55000000);
  static const color263478F6 = Color(0X263478F6);
  static const colorFF777777 = Color(0XFF777777);
  static const colorFFE8F5E9 = Color(0XFFE8F5E9);
  static const colorFFBBDEFB = Color(0XFFBBDEFB);
  static const colorFF1A1A2E = Color(0XFF1A1A2E);
  static const colorFFFFCCBC = Color(0XFFFFCCBC);
  static const colorFFFFF3E0 = Color(0XFFFFF3E0);
  static const colorFFE65100 = Color(0XFFE65100);
  static const colorFF2E7D32 = Color(0XFF2E7D32);
  static const colorFFE97917 = Color(0XFFE97917);
  static const colorFFC62828 = appRed;
  static const colorFFFFEBEE = Color(0XFFFFEBEE);
  static const colorFFF0F1F2 = Color(0XFFF0F1F2);
  static const colorFFE7E7E7 = Color(0XFFE7E7E7);
  static const colorFF9A4D00 = Color(0XFF9A4D00);
  static const colorFF50617A = Color(0XFF50617A);
  static const colorFF2B3A52 = Color(0XFF2B3A52);
  static const colorFF4D5E78 = Color(0XFF4D5E78);
  static const colorFF334155 = Color(0XFF334155);
  static const colorFF5F6F86 = Color(0XFF5F6F86);
  static const colorFF52627B = Color(0XFF52627B);
  static const colorFFEFF2F8 = Color(0XFFEFF2F8);
  static const colorFF1D2735 = Color(0XFF1D2735);
  static const colorFFEDE7F6 = neutralSurface;
  static const colorFF0E7A4D = Color(0XFF0E7A4D);
  static const colorFF3F4A5B = Color(0XFF3F4A5B);
  static const colorFF1E2A39 = Color(0XFF1E2A39);
  static const colorFF5B3A9A = destino;
  static const colorFFEAF7EF = Color(0XFFEAF7EF);
  static const colorFFF1F4F9 = Color(0XFFF1F4F9);
  static const colorFF273142 = Color(0XFF273142);
  static const appearanceColorFF009EE3 = Color(0xFF009EE3);
  static const appearanceColorFF04458F = Color(0xFF04458F);
  static const appearanceColorFF101010 = Color(0xFF101010);
  static const appearanceColorFF171717 = Color(0xFF171717);
  static const appearanceColorFF28A66A = Color(0xFF28A66A);
  static const appearanceColorFF5A0DB5 = Color(0xFF5A0DB5);
  static const appearanceColorFFB7D1FF = Color(0xFFB7D1FF);
  static const appearanceColorFFD8D8D8 = Color(0xFFD8D8D8);
  static const appearanceColorFFDCE5F4 = Color(0xFFDCE5F4);
  static const appearanceColorFFE7E5EA = Color(0xFFE7E5EA);
  static const appearanceColorFFE99B21 = Color(0xFFE99B21);
  static const appearanceColorFFF0F1F4 = Color(0xFFF0F1F4);
  static const appearanceColorFFF1F1F4 = Color(0xFFF1F1F4);
  static const appearanceColorFFF2E8FA = Color(0xFFF2E8FA);
  static const appearanceColorFFF4F1F6 = Color(0xFFF4F1F6);
  static const appearanceColorFFF4F4F4 = Color(0xFFF4F4F4);
  static const appearanceColorFFFF6980 = Color(0xFFFF6980);
  static const appearanceColorFFFFB648 = Color(0xFFFFB648);
  static const rideRadarCameraFallbackBackground = Color(0xFF17191F);
  static const rideRadarCameraGuidanceScrim = Color(0x99000000);
  static const rideRadarDirectionArcColor = Color(0x6B000000);
  static const destinationBadgeAccent = Color(0xFFEB1D36);
  static const destinationFareSurface = Color(0x1AEB1D36);
  static const storeOpenIndicatorColor = colorFF1DB56A;
  static const storeClosedIndicatorColor = Color(0xFFE53935);
  static const destinationFilterSelectedBackground = Color(0xFFEAF0FF);
  static const destinationFilterBorder = Color(0xFFD5D9E2);
  static const destinationSearchInputBorder = Color(0xFFB6C5E5);
  static const nativeDriverGpsSyncWaitingColor = Color(0xFF8A6500);
  static const nativeDriverGpsSyncConfirmedColor = Color(0xFF18794E);
  static const nativeDriverGpsSyncFailureColor = Color(0xFFB3261E);
  static const nativeDriverGpsSyncPanelBackground = Color(0xF5FFFFFF);
  static const nativeDriverGpsSyncPanelText = Color(0xFF202124);
  static const driverSocialFeedWarmSky = Color(0xFF889CCB);
  static const driverSocialFeedWarmHorizon = Color(0xFFF0AD88);
  static const driverSocialFeedWarmGround = Color(0xFFFAE0B4);
  static const driverSocialFeedCoolSky = Color(0xFF6D96BE);
  static const driverSocialFeedCoolHorizon = Color(0xFFB7C7D7);
  static const driverSocialFeedCoolGround = Color(0xFFE7D8C8);
  static const driverSocialFeedWarmSun = Color(0xFFFFD18B);
  static const driverSocialFeedCoolSun = Color(0xFFF4E8C9);
  static const driverSocialFeedDistantBuildings = Color(0xFF697E9D);
  static const driverSocialFeedBuildingWindows = Color(0xFFE9D9B6);
  static const driverSocialFeedGround = Color(0xFF47566D);
  static const driverSocialFeedRoad = Color(0xFF303C52);
  static const driverSocialFeedLaneMarking = Color(0xFFF1D7A5);
  static const driverSocialFeedDashboard = Color(0xFF202B3E);
  static const driverSocialAccent = Color(0xFF6038EA);
  static const driverSocialHeaderInk = Color(0xFF1E2340);
  static const driverSocialUnselectedTab = Color(0xFF74788F);
  static const driverSocialScreenBackground = Color(0xFF171A30);
  static const driverSocialIconMuted = Color(0xFF626985);
  static const driverSocialStickerSurface = Color(0xFFF4F1FB);
  static const driverSocialMediaPlaceholder = Color(0xFFF2F2F2);
  static const driverSocialMediaBorder = Color(0xFF757575);
  static const driverSocialTextMuted = Color(0xFF77758A);
  static const driverSocialStatusPositive = Color(0xFF20A76B);
  static const driverSocialStatusWarning = Color(0xFFEE8A27);
  static const driverSocialSecondaryInk = Color(0xFF69677A);
  static const driverSocialStoryGradientPurple = Color(0xFF6237F1);
  static const driverSocialStoryGradientPink = Color(0xFFE44EB8);
  static const driverSocialStoryGradientGold = Color(0xFFE8AE48);
  static const driverSocialStoryTitleInk = Color(0xFF1E293B);
  static const driverSocialOutline = Color(0xFFE9EAF4);
  static const driverSocialShadowColor = Color(0x163D4B89);
  static const driverSocialBlueAccent = Color(0xFF2678F5);
  static const driverSocialTextSubtle = Color(0xFF727A98);
  static const driverSocialIconSubtle = Color(0xFF646B89);
  static const driverSocialInfoSurface = Color(0xFFF1F6FF);
  static const driverSocialInfoInk = Color(0xFF315A94);
  static const driverSocialStoryAccent = Color(0xFFEF3F70);
  static const driverSocialDeepInk = Color(0xFF303A65);
  static const driverSocialPurpleSurface = Color(0xFFF0ECFF);
  static const driverSocialScrim = Color(0xB5202030);
  static const driverSocialCardSurface = Color(0xFFE7E9F7);
  static const driverSocialPostGradientPurple = Color(0xFF663DFF);
  static const driverSocialPostGradientPink = Color(0xFFE94DB5);
  static const driverSocialPostGradientGold = Color(0xFFEBAE48);
  static const driverSocialDivider = Color(0xFFDBDBDB);
  static const driverSocialConnectionGreen = Color(0xFF238A66);
  static const driverSocialConnectionRed = Color(0xFFB44454);
  static const driverSocialConnectionPurple = Color(0xFF8757A6);
  static const driverSocialActionAccent = Color(0xFF6536F4);
  static const driverStoryEditorStickerYellow = Color(0xFFFFD54F);
  static const driverStoryEditorStickerPink = Color(0xFFFF4F8B);
  static const driverStoryEditorStickerBlue = Color(0xFF64B5F6);
  static const driverStoryEditorStickerGreen = Color(0xFF69D99A);
  static const driverStoryEditorErrorText = Color(0xFFFFA8A8);
  static const providerSettingsHighlightSurface = Color(0xFFF2EEFF);
  static const providerSettingsCardShadowColor = Color(0x103B4566);
  static const providerProfileAccent = Color(0xFF4B1DFF);
  static const providerNavigationInactiveIcon = Color(0xFF667085);
  static const providerProfileCarIconColor = Color(0xFF3611B8);
  static const providerProfileTerminalBodyColor = Color(0xFF1E538B);
  static const providerProfileTerminalAlertColor = Color(0xFF8B1E1E);
  static const providerProfileTerminalKeyHighlight = Color(0xFFE3B24F);
  static const providerProfileTerminalKeyConfirm = Color(0xFF179F1A);
  static const providerProfileTerminalKeySurface = Color(0xFFF8F7F8);
  static const providerProfilePaymentHandColor = Color(0xFFFFE5C2);
  static const providerProfileNetworkLeftColor = Color(0xFF5C5F66);
  static const providerProfileNetworkRightColor = Color(0xFFE34F87);
  static const providerProfileNetworkCenterColor = Color(0xFF4D97FF);
  static const providerProfileNetworkCenterHighlight = Color(0xFF4DB5FF);
  static const providerProfileAvatarLeftColor = Color(0xFF1DB281);
  static const providerProfileAvatarRightColor = Color(0xFF99F56C);
  static const providerProfileNetworkLeftAccent = Color(0xFF2A5EA5);
  static const providerProfileNetworkRightAccent = Color(0xFF2682FF);
  static const providerProfileWalletCardColor = Color(0xFF7763FF);
  static const providerProfileAvatarGradientBlue = Color(0xFF3FA6FF);
  static const providerProfileAvatarGradientPurple = Color(0xFFAB42E8);
  static const providerProfileAvatarGradientPink = Color(0xFFFF4E9A);
  static const providerProfileAvatarGradientGold = Color(0xFFFFC541);
  static const providerProfileAvatarGradientGreen = Color(0xFF39C879);
  static const providerProfileAvatarSurface = Color(0xFFE9E9F1);
  static const providerProfilePrimaryText = Color(0xFF111327);
  static const providerProfileSecondaryText = Color(0xFF646982);
  static const providerProfileActionShadowColor = Color(0x183E4B75);
  static const providerProfileActionIcon = Color(0xFF41465F);
  static const providerProfileBadge = Color(0xFFEF4056);
  static const providerProfileVehicleCardSurface = Color(0xFFF9FAFC);
  static const providerProfileVehicleCardBorder = Color(0xFFD8DDE8);
  static const providerProfileRatingAccent = Color(0xFFF0A51B);
  static const providerProfileVehicleRating = Color(0xFF414760);
  static const providerProfileDestructiveText = Color(0xFF25253A);
  static const providerProfileDivider = Color(0xFFE9EBF2);
  static const providerProfileMutedText = Color(0xFF626982);
  static const providerProfileChevron = Color(0xFF5C6278);
  static const providerProfileReady = Color(0xFF2DBB66);
  static const providerProfileNotReady = Color(0xFFEEA32C);
  static const providerProfileReadyShadowColor = Color(0x223D6F50);
  static const rideRadarMapFallbackSurface = Color(0xFFE8EDF2);
  static const radiusInput = 14.0;
  static const radiusButton = 14.0;
  static const radiusCard = 22.0;
  static const driverRadiusCard = 18.0;
  static const buttonHeight = 52.0;
  static const controlTouchTarget = 48.0;
  static const driverButtonHeight = 54.0;
  static const iconSmall = 18.0;
  static const iconMedium = 22.0;
  static const iconLarge = 28.0;

  static const spacing2 = 2.0;
  static const spacing4 = 4.0;
  static const spacing6 = 6.0;
  static const spacing8 = 8.0;
  static const spacing10 = 10.0;
  static const spacing12 = 12.0;
  static const spacing14 = 14.0;
  static const spacing16 = 16.0;
  static const spacing18 = 18.0;
  static const spacing20 = 20.0;
  static const spacing22 = 22.0;
  static const spacing24 = 24.0;
  static const spacing28 = 28.0;
  static const spacing32 = 32.0;
  static const spacing0 = 0.0;
  static const spacing1 = 1.0;
  static const spacing3 = 3.0;
  static const spacing5 = 5.0;
  static const spacing7 = 7.0;
  static const spacing9 = 9.0;
  static const spacing11 = 11.0;
  static const spacing13 = 13.0;
  static const spacing15 = 15.0;
  static const spacing26 = 26.0;
  static const spacing30 = 30.0;
  static const spacing40 = 40.0;
  static const spacing42 = 42.0;
  static const spacing51 = 51.0;
  static const spacing52 = 52.0;
  static const spacing56 = 56.0;
  static const spacing62 = 62.0;
  static const spacing72 = 72.0;
  static const spacing96 = 96.0;
  static const spacingPoint02 = 0.02;
  static const layoutOffset0_8 = Offset(0, 8);
  static const layoutOffset0_6 = Offset(0, 6);
  static const layoutOffset0_5 = Offset(0, 5);
  static const layoutOffset0_2 = Offset(0, 2);
  static const layoutOffset0_1 = Offset(0, 1);
  static const layoutOffset0Minus18 = Offset(0, -18);
  static const layoutSize0 = 0.0;
  static const layoutSize0_8 = 0.8;
  static const layoutSize1 = 1.0;
  static const layoutSize1_02 = 1.02;
  static const layoutSize1_05 = 1.05;
  static const layoutSize1_1 = 1.1;
  static const layoutSize1_15 = 1.15;
  static const layoutSize1_2 = 1.2;
  static const layoutSize1_25 = 1.25;
  static const layoutSize1_3 = 1.3;
  static const layoutSize1_35 = 1.35;
  static const layoutSize1_4 = 1.4;
  static const layoutSize1_45 = 1.45;
  static const layoutSize1_5 = 1.5;
  static const layoutSize1_55 = 1.55;
  static const layoutSize2 = 2.0;
  static const layoutSize2_5 = 2.5;
  static const layoutSize3 = 3.0;
  static const layoutSize4 = 4.0;
  static const layoutSize5 = 5.0;
  static const layoutSize6 = 6.0;
  static const layoutSize7 = 7.0;
  static const layoutSize8 = 8.0;
  static const layoutSize9 = 9.0;
  static const layoutSize10 = 10.0;
  static const layoutSize11 = 11.0;
  static const layoutSize12 = 12.0;
  static const layoutSize13 = 13.0;
  static const layoutSize14 = 14.0;
  static const layoutSize15 = 15.0;
  static const layoutSize16 = 16.0;
  static const layoutSize17 = 17.0;
  static const layoutSize18 = 18.0;
  static const layoutSize19 = 19.0;
  static const layoutSize20 = 20.0;
  static const layoutSize21 = 21.0;
  static const layoutSize22 = 22.0;
  static const layoutSize23 = 23.0;
  static const layoutSize24 = 24.0;
  static const layoutSize25 = 25.0;
  static const layoutSize26 = 26.0;
  static const layoutSize28 = 28.0;
  static const layoutSize30 = 30.0;
  static const layoutSize32 = 32.0;
  static const layoutSize34 = 34.0;
  static const layoutSize36 = 36.0;
  static const layoutSize38 = 38.0;
  static const layoutSize40 = 40.0;
  static const layoutSize42 = 42.0;
  static const layoutSize44 = 44.0;
  static const layoutSize46 = 46.0;
  static const layoutSize48 = 48.0;
  static const layoutSize50 = 50.0;
  static const layoutSize52 = 52.0;
  static const layoutSize54 = 54.0;
  static const layoutSize56 = 56.0;
  static const layoutSize58 = 58.0;
  static const layoutSize60 = 60.0;
  static const layoutSize62 = 62.0;
  static const layoutSize64 = 64.0;
  static const layoutSize66 = 66.0;
  static const layoutSize68 = 68.0;
  static const layoutSize72 = 72.0;
  static const layoutSize74 = 74.0;
  static const layoutSize76 = 76.0;
  static const layoutSize78 = 78.0;
  static const layoutSize80 = 80.0;
  static const layoutSize82 = 82.0;
  static const layoutSize88 = 88.0;
  static const layoutSize90 = 90.0;
  static const layoutSize92 = 92.0;
  static const layoutSize96 = 96.0;
  static const layoutSize100 = 100.0;
  static const layoutSize104 = 104.0;
  static const layoutSize108 = 108.0;
  static const layoutSize110 = 110.0;
  static const layoutSize112 = 112.0;
  static const layoutSize124 = 124.0;
  static const layoutSize126 = 126.0;
  static const layoutSize132 = 132.0;
  static const layoutSize140 = 140.0;
  static const layoutSize148 = 148.0;
  static const layoutSize150 = 150.0;
  static const layoutSize152 = 152.0;
  static const layoutSize160 = 160.0;
  static const layoutSize170 = 170.0;
  static const layoutSize176 = 176.0;
  static const layoutSize180 = 180.0;
  static const layoutSize188 = 188.0;
  static const layoutSize190 = 190.0;
  static const layoutSize200 = 200.0;
  static const layoutSize210 = 210.0;
  static const layoutSize220 = 220.0;
  static const layoutSize240 = 240.0;
  static const layoutSize250 = 250.0;
  static const layoutSize270 = 270.0;
  static const layoutSize280 = 280.0;
  static const layoutSize312 = 312.0;
  static const layoutSize420 = 420.0;
  static const layoutSize440 = 440.0;
  static const layoutSize500 = 500.0;

  static const fontFamily = 'Roboto';
  static const fontFamilyMonospace = 'monospace';
  static const fontSizeMicro = 10.0;
  static const fontSizeCaptionSmall = 11.0;
  static const fontSizeCaption = 12.0;
  static const fontSizeSmall = 13.0;
  static const fontSizeBody = 14.0;
  static const fontSizeBodyCompact = 15.0;
  static const fontSizeBodyLarge = 16.0;
  static const fontSizeLarge = 17.0;
  static const fontSizeTitle = 18.0;
  static const fontSizeTitleLarge = 19.0;
  static const fontSizeHeading = 20.0;
  static const fontSizeDisplaySmall = 22.0;
  static const fontSizeDisplay = 24.0;
  static const fontSizeMicroSmall = 9.0;
  static const fontSizeCaptionCompact = 11.5;
  static const fontSizeBodyHalf = 12.5;
  static const fontSizeSmallHalf = 13.5;
  static const fontSizeBodyHalfLarge = 14.5;
  static const fontSizeHeadingSmall = 21.0;
  static const fontSizeHeadingLarge = 25.0;
  static const fontSizeDisplayLarge = 26.0;
  static const fontSizeDisplayHeading = 28.0;
  static const fontSizeDisplayLargeHeading = 30.0;
  static const fontSizeDisplayExtraLarge = 32.0;
  static const fontSizeSmallest = 8.0;
  static const fontSize10_5 = 10.5;
  static const fontSize15_5 = 15.5;
  static const driverSocialStoryTextFontSize = 15.625;
  static const driverSocialStoryTitleFontSize = 18.75;
  static const rideRadarMapVehicleIconFontSize = 44.0;
  static const fontSize23 = 23.0;
  static const fontSize27 = 27.0;
  static const fontWeightLight = FontWeight.w300;
  static const fontWeightRegular = FontWeight.w400;
  static const fontWeightMedium = FontWeight.w500;
  static const fontWeightSemiBold = FontWeight.w600;
  static const fontWeightBold = FontWeight.w700;
  static const fontWeightExtraBold = FontWeight.w800;
  static const fontWeightBlack = FontWeight.w900;
  static const fontWeightNormal = FontWeight.normal;
  static const letterSpacingMinus2_2 = -2.2;
  static const letterSpacingMinus1 = -1.0;
  static const letterSpacingMinus0_8 = -0.8;
  static const letterSpacingMinus0_7 = -0.7;
  static const letterSpacingMinus0_6 = -0.6;
  static const letterSpacingMinus0_4 = -0.4;
  static const letterSpacing0_2 = 0.2;
  static const letterSpacing0_4 = 0.4;
  static const letterSpacing0_5 = 0.5;
  static const letterSpacing0_6 = 0.6;
  static const letterSpacing0_8 = 0.8;
  static const letterSpacing1 = 1.0;
  static const letterSpacing1_1 = 1.1;
  static const letterSpacing1_2 = 1.2;
  static const letterSpacing1_5 = 1.5;
  static const letterSpacing3 = 3.0;
  static const letterSpacing4 = 4.0;
  static const letterSpacing5 = 5.0;
  static const letterSpacing6 = 6.0;
  static const textDecorationLineThrough = TextDecoration.lineThrough;
  static const componentShadow01 = BoxShadow(
    color: AppAppearance.color10000000,
    blurRadius: AppAppearance.layoutSize8,
    offset: AppAppearance.rideMapOverlayShadowOffset,
  );
  static const componentShadow02 = BoxShadow(
    color: AppAppearance.color18000000,
    blurRadius: AppAppearance.layoutSize3,
    offset: AppAppearance.layoutOffset0_1,
  );
  static const componentShadow03 = BoxShadow(
    color: AppAppearance.rideMapOverlayShadowSubtle,
    blurRadius: AppAppearance.layoutSize10,
    offset: AppAppearance.rideMapOverlayShadowOffset,
  );
  static const componentShadow04 = BoxShadow(
    color: AppAppearance.rideMapOverlayShadowSubtle,
    blurRadius: AppAppearance.layoutSize8,
    offset: AppAppearance.rideMapOverlayShadowOffset,
  );
  static const componentShadow05 = BoxShadow(
    color: AppAppearance.color1A000000,
    blurRadius: AppAppearance.layoutSize20,
    offset: AppAppearance.deliverySheetShadowOffset,
  );
  static const componentShadow06 = BoxShadow(
    color: AppAppearance.rideCategorySelectionSurface,
    blurRadius: AppAppearance.layoutSize14,
    offset: AppAppearance.layoutOffset0_5,
  );
  static const componentShadow07 = BoxShadow(
    color: AppAppearance.rideMapOverlayShadow,
    blurRadius: AppAppearance.rideMapOverlayShadowBlur,
    offset: AppAppearance.rideMapOverlayShadowOffset,
  );
  static const componentShadow08 = BoxShadow(
    color: AppAppearance.rideMapOverlayShadowSubtle,
    blurRadius: AppAppearance.rideMapOverlayShadowBlur,
    offset: AppAppearance.rideMapOverlayShadowOffset,
  );
  static const componentShadow09 = BoxShadow(
    color: AppAppearance.deliveryIslandShadow,
    blurRadius: AppAppearance.deliveryIslandShadowBlur,
    offset: AppAppearance.deliveryIslandShadowOffset,
  );
  static const componentShadow10 = BoxShadow(
    color: AppAppearance.deliverySheetShadow,
    blurRadius: AppAppearance.deliverySheetShadowBlur,
    offset: AppAppearance.deliverySheetShadowOffset,
  );
  static const componentShadow11 = BoxShadow(
    color: AppAppearance.paletteBlack26,
    blurRadius: AppAppearance.layoutSize10,
    offset: AppAppearance.deliveryIslandShadowOffset,
  );
  static const componentShadow12 = BoxShadow(
    color: AppAppearance.paletteBlack12,
    blurRadius: AppAppearance.layoutSize12,
    offset: AppAppearance.deliveryIslandShadowOffset,
  );
  static const componentShadow13 = BoxShadow(
    color: AppAppearance.color140B1C30,
    blurRadius: AppAppearance.layoutSize18,
    offset: AppAppearance.layoutOffset0_8,
  );
  static const componentShadow14 = BoxShadow(
    color: AppAppearance.color100B1C30,
    blurRadius: AppAppearance.layoutSize18,
    offset: AppAppearance.layoutOffset0_8,
  );
  static const componentShadow15 = BoxShadow(
    color: AppAppearance.color18000000,
    blurRadius: AppAppearance.layoutSize16,
    offset: AppAppearance.deliverySheetShadowOffset,
  );
  static const componentShadow16 = BoxShadow(
    color: AppAppearance.driverNavigationShadow,
    blurRadius: AppAppearance.driverNavigationShadowBlur,
    offset: AppAppearance.driverNavigationShadowOffset,
  );
  static const componentShadow17 = BoxShadow(
    color: AppAppearance.mapShadowColor,
    blurRadius: AppAppearance.mapPinShadowBlur,
  );
  static const componentShadow18 = BoxShadow(
    color: AppAppearance.color33000000,
    blurRadius: AppAppearance.layoutSize5,
    offset: AppAppearance.layoutOffset0_2,
  );
  static const componentShadow19 = BoxShadow(
    color: AppAppearance.color55000000,
    blurRadius: AppAppearance.layoutSize4,
  );
  static const componentShadow20 = BoxShadow(
    color: AppAppearance.color44000000,
    blurRadius: AppAppearance.layoutSize4,
  );
  static const nativeDriverGpsSyncPanelShadow = BoxShadow(
    color: AppAppearance.color33000000,
    blurRadius: AppAppearance.layoutSize8,
    offset: AppAppearance.rideMapOverlayShadowOffset,
  );
  static const componentShadow21 = BoxShadow(
    color: AppAppearance.mapShadowColor,
    blurRadius: AppAppearance.mapRouteAddressShadowBlur,
    offset: AppAppearance.rideMapOverlayShadowOffset,
  );
  static const componentShadow22 = BoxShadow(
    color: AppAppearance.paletteWhite,
    blurRadius: AppAppearance.layoutSize6,
    offset: Offset(0, 2),
  );
  static const componentShadow23 = BoxShadow(
    color: AppAppearance.rideMapOverlayShadowSubtle,
    blurRadius: AppAppearance.layoutSize8,
    offset: Offset(0, 3),
  );
  static const providerSettingsCardShadow = BoxShadow(
    color: AppAppearance.providerSettingsCardShadowColor,
    blurRadius: AppAppearance.layoutSize16,
    offset: AppAppearance.layoutOffset0_5,
  );
  static const providerProfileReadyMarkShadow = BoxShadow(
    color: AppAppearance.providerProfileReadyShadowColor,
    blurRadius: AppAppearance.layoutSize5,
    offset: AppAppearance.layoutOffset0_2,
  );
  static BoxShadow get mapControlShadow => BoxShadow(
    color: paletteBlack.withValues(alpha: 0.15),
    blurRadius: layoutSize6,
    offset: layoutOffset0_2,
  );
  static BoxShadow get exploreSelectedCardShadow => BoxShadow(
    color: paletteBlack.withValues(alpha: 0.04),
    blurRadius: layoutSize8,
    offset: layoutOffset0_2,
  );
  static BoxShadow get subtlePanelShadow => BoxShadow(
    color: paletteBlack.withValues(alpha: 0.04),
    blurRadius: layoutSize18,
    offset: layoutOffset0_8,
  );
  static BoxShadow get subtleCardShadow => BoxShadow(
    color: paletteBlack.withValues(alpha: 0.05),
    blurRadius: layoutSize18,
    offset: layoutOffset0_6,
  );
  static BoxShadow get rideMapOverlayBoxShadow => BoxShadow(
    color: paletteBlack.withValues(alpha: 0.15),
    blurRadius: layoutSize12,
    offset: rideMapOverlayShadowOffset,
  );
  static BoxShadow get deliveryIslandBoxShadow => BoxShadow(
    color: paletteBlack.withValues(alpha: 0.16),
    blurRadius: layoutSize14,
    offset: deliveryIslandShadowOffset,
  );
  static BoxShadow get deliveryOptionShadow => BoxShadow(
    color: paletteBlack.withValues(alpha: 0.15),
    blurRadius: layoutSize10,
    offset: deliveryIslandShadowOffset,
  );
  static BoxShadow get productCardShadow => BoxShadow(
    color: paletteBlack.withValues(alpha: 0.04),
    blurRadius: layoutSize16,
    offset: layoutOffset0_5,
  );
  static BoxShadow notifyingDriverGlow(double alpha) => BoxShadow(
    color: BrandColors.primary.withValues(alpha: (alpha * 0.5).clamp(0.0, 1.0)),
    blurRadius: layoutSize18,
    spreadRadius: layoutSize4,
  );
  static const mercadoPagoCardFormCss = '''
* { box-sizing: border-box; }
html, body { background: #fff; }
body { margin: 0; padding: 12px; color: #1D2433; font-family: Arial, sans-serif; }
form { display: flex; flex-direction: column; gap: 8px; }
label { font-size: 13px; font-weight: 600; }
.field, input, select { width: 100%; min-height: 46px; padding: 0 10px; border: 1px solid #D5D9E2; border-radius: 10px; background: #F7F7FA; color: #1D2433; font: 16px Arial, sans-serif; }
.field { display: flex; flex: 0 0 48px; align-items: center; height: 48px; min-height: 48px; overflow: hidden; }
input:focus-visible, select:focus-visible { outline: 2px solid #000; outline-offset: 2px; }
button { min-height: 52px; border: 0; border-radius: 12px; color: #fff; background: #000; font: 700 15px Arial, sans-serif; }
button:disabled { opacity: .55; }
#message { margin: 0; color: #9B1C1C; font-size: 13px; line-height: 19px; }
#message:empty { display: none; }
[hidden] { display: none !important; }
''';
  static const mercadoPagoSandboxCardFieldsCss = '''
* { box-sizing: border-box; }
html, body { min-height: 100%; background: #fff; }
body { margin: 0; padding: 12px; color: #1D2433; font-family: Arial, sans-serif; }
form { display: flex; flex-direction: column; gap: 10px; }
label { font-size: 13px; font-weight: 600; }
.field, input, select { width: 100%; min-height: 46px; padding: 0 10px; border: 1px solid #D5D9E2; border-radius: 10px; background: #F7F7FA; color: #1D2433; font: 16px Arial, sans-serif; }
.field { display: flex; align-items: center; overflow: hidden; }
input:focus-visible, select:focus-visible { outline: 2px solid #000; outline-offset: 2px; }
button { min-height: 48px; border: 0; border-radius: 12px; color: #fff; background: #000; font: 700 15px Arial, sans-serif; }
button:disabled { opacity: .55; }
#message { margin: 0; color: #9B1C1C; font-size: 13px; line-height: 19px; }
#message:empty { display: none; }
[hidden] { display: none !important; }
''';

  static const radiusTight = 8.0;
  static const radiusSmall = 10.0;
  static const radiusMedium = 12.0;
  static const radiusCardSmall = 16.0;
  static const radiusLarge = 18.0;
  static const radiusXLarge = 20.0;
  static const radiusDialog = 24.0;
  static const radiusSheet = 28.0;
  static const radiusPill = 999.0;
  static const radiusNone = 0.0;
  static const radiusMinimal = 1.0;
  static const radiusMicro = 2.0;
  static const radiusExtraTight = 3.0;
  static const radiusThin = 4.0;
  static const radiusTiny = 5.0;
  static const radiusTightest = 6.0;
  static const radiusSmallPlus = 7.0;
  static const radiusSmallPlusFour = 11.0;
  static const radiusLargeSmall = 17.0;
  static const radiusLargePlus = 26.0;
  static const radiusExtraLarge = 32.0;
  static const radiusMaximum = 40.0;
  static const driverSocialNetworkStatusIconRadius = 15.0;
  static const rideRadarCourierCardRadius = 36.0;
  static const rideRadarDirectionCardRadius = 34.0;
  static const clientStoreImageRadius = 48.0;
  static const driverSocialStoryAvatarTapRadius = 59.375;

  static const storefrontInk = Color(0xFF111111);
  static const storefrontMuted = Color(0xFF666666);
  static const storefrontCanvas = background;
  static const storefrontSurface = neutralSurface;
  static const storefrontSubtle = neutralSurface;
  static const storefrontBorder = neutralGray;
  static const storefrontButtonRadius = 16.0;
  static const storefrontCardRadius = 16.0;
  static const storefrontDialogRadius = 20.0;
  static const storefrontInputRadius = 14.0;
  static const storefrontButtonHeight = 52.0;
  static const storefrontOutlinedButtonHeight = 48.0;
  static const storefrontIconButtonTarget = 48.0;
  static const storefrontButtonFontSize = 16.0;
  static const storefrontButtonFontWeight = FontWeight.w700;
  static const storefrontCardBorderWidth = 1.0;
  static const storefrontFocusBorderWidth = 2.0;
  static const storefrontCheckboxRadius = 4.0;

  static const freshBuyerBrand = destino;
  static const freshBuyerProfileTabSelected = appRed;
  static const freshBuyerInk = ink;
  static const freshBuyerMuted = muted;
  static const freshBuyerSurface = neutralSurface;
  static const freshBuyerCard = neutralSurface;
  static const freshBuyerCanvas = background;
  static const freshBuyerBorder = neutralGray;
  static const freshBuyerPositive = Color(0xFF1C7C54);
  static const freshBuyerPositiveSurface = Color(0xFFEAF7F1);
  static const freshBuyerPharmacy = appRed;
  static const freshBuyerPharmacyAction = Color(0xFFC21845);
  static const freshBuyerPharmacySurface = Color(0xFFFFF1F4);
  static const freshBuyerPharmacyBorder = Color(0xFFFFC5D1);
  static const freshBuyerMarket = Color(0xFF2563EB);
  static const freshBuyerFood = freshBuyerProfileTabSelected;
  static const freshBuyerPet = destino;
  static const freshBuyerDefaultStore = Color(0xFF059669);
  static const freshBuyerFontFamily = 'Urbanist';
  static const freshBuyerInputRadius = 16.0;
  static const freshBuyerCardRadius = 18.0;
  static const freshBuyerButtonRadius = 18.0;
  static const freshBuyerButtonHeight = 52.0;
  static const freshBuyerButtonFontSize = 16.0;
  static const freshBuyerButtonFontWeight = FontWeight.w700;
  static const freshBuyerCardBorderWidth = 0.8;
  static const freshBuyerInputBorderWidth = 0.8;
  static const freshBuyerFocusedInputBorderWidth = 2.0;
  static const freshBuyerOnBrand = Colors.white;

  static const rideCategorySelectionSurface = Color(0x14000000);
  static const rideCategoryPrimaryText = Color(0xDD000000);
  static const rideCategoryNeutral = neutralSurface;
  static const rideCategorySecondaryText = Color(0xFF757575);
  static const ridePaymentGreen = Color(0xFF008A4B);
  static const ridePaymentBorder = neutralGray;
  static const ridePaymentMuted = Color(0x8A000000);
  static const ridePaymentDivider = Color(0x42000000);
  static const ridePaymentText = Colors.black;
  static const ridePaymentIconRadius = 2.0;
  static const rideSummaryProviderSurface = neutralSurface;
  static const rideFareLineVerticalPadding = 5.0;
  static const rideWarningBorder = Color(0xFFFFD591);
  static const rideWarningText = Color(0xFF7A4B00);
  static const ridePaymentFailedSurface = Color(0xFFFFF1F1);
  static const ridePaymentFailedBorder = Color(0xFFEBC3C3);
  static const ridePaymentFailedText = Color(0xFF7A1F1F);
  static const rideWaitingSurface = Color(0xFFEAF7F0);
  static const ridePickupPhotoFallback = neutralSurface;
  static const rideSummarySurface = neutralSurface;
  static const rideRatingStar = Color(0xFFF2A900);
  static const ridePinSurface = Color(0xFFFFF4D6);
  static const ridePinBorder = Color(0xFFF1C75B);
  static const ridePinLock = Color(0xFF9A6A00);
  static const rideDriverMapIcon = Color(0xFF14532D);
  static const rideMapOverlay = Color(0xF5FFFFFF);
  static const rideMapOverlayShadow = Color(0x24000000);
  static const rideMapOverlayShadowSubtle = Color(0x22000000);
  static const rideRetryCancelBorderWidth = 1.2;
  static const swipeConfirmMidColor = Color(0xFFEAB308);
  static const swipeConfirmDoneColor = Color(0xDD000000);
  static const providerSwipeIdleColor = providerPrimary;
  static const providerSwipeSelectedColor = appRed;
  static const providerSwipeTextColor = rideStatusWhite;
  static const swipeConfirmLabelThreshold = 0.45;
  static const swipeConfirmThumbSize = 52.0;
  static const swipeConfirmEdgePadding = 4.0;
  static const swipeConfirmCompletionThreshold = 0.92;
  static const driverNavigationSurface = Colors.white;
  static const driverNavigationShadow = Color(0x1F000000);
  static const driverNavigationShadowBlur = 24.0;
  static const driverNavigationShadowOffset = Offset(0, 10);
  static const driverNavigationIconContainerSize = 48.0;
  static const driverNavigationItemLabelGap = 2.0;
  static const driverNavigationPointLabelGap = 1.0;
  static const driverNavigationPointWidth = 84.0;
  static const driverNavigationPointHeight = 52.0;
  static const driverNavigationMachineWidth = 34.0;
  static const driverNavigationMachineHeight = 30.0;
  static const driverNavigationMachineSize = 29.0;
  static const driverNavigationStatusSize = 16.0;
  static const driverNavigationStatusIconSize = 11.0;
  static const driverNavigationStatusProgressSize = 11.0;
  static const driverNavigationStatusProgressStroke = 2.0;
  static const driverNavigationStatusRight = -3.0;
  static const driverNavigationStatusBottom = -1.0;
  static const deliveryDecline = appRed;
  static const deliveryDeclineBorder = appRed;
  static const deliveryAccept = Color(0xFF388E3C);
  static const deliveryDeclineOfferWidth = 110.0;
  static const deliveryDeclineOfferHeight = 64.0;
  static const deliveryAcceptButtonHeight = 52.0;
  static const deliveryDeclineBorderRadius = radiusCardSmall;
  static const deliveryActionTextWeight = FontWeight.bold;
  static const deliveryItemImageSize = 44.0;
  static const deliveryOfferAmountFontSize = fontSizeDisplay;
  static const deliveryOfferStoreNameFontSize = fontSizeHeading;
  static const deliveryOfferAcceptSwipeHeight = 64.0;
  static const deliveryInvitationRejectMinimumSize = Size(48, 48);
  static const deliveryStoreMarkerSize = 52.0;
  static const deliveryStoreMarkerElevation = 4.0;
  static const deliveryIslandWidth = 258.0;
  static const deliveryIslandExpandedHeight = 224.0;
  static const deliveryIslandCollapsedHeight = 72.0;
  static const deliveryIslandExpandedRadius = 22.0;
  static const deliveryIslandCollapsedRadius = 28.0;
  static const deliveryIslandBorderWidth = 1.5;
  static const deliveryIslandShadow = Color(0x42000000);
  static const deliveryIslandShadowBlur = 10.0;
  static const deliveryIslandShadowOffset = Offset(0, 4);
  static const deliveryIslandVerticalPadding = 5.0;
  static const deliveryIslandBalanceBadgeSize = 58.0;
  static const deliveryIslandBalanceBadgePadding = 5.0;
  static const deliveryIslandCurrencyFontSize = fontSizeMicro - 1;
  static const deliveryIslandTextLineHeight = 1.0;
  static const deliveryIslandTapRadius = radiusXLarge;
  static const deliveryIslandStatusIndicatorSize = 18.0;
  static const deliveryIslandStatusDotSize = 9.0;
  static const deliveryIslandStatusGap = 7.0;
  static const deliverySheetShadow = Color(0x26000000);
  static const deliverySheetShadowBlur = 18.0;
  static const deliverySheetShadowOffset = Offset(0, -4);
  static const deliverySheetDragHandleWidth = 40.0;
  static const deliverySheetDragHandleHeight = 4.0;
  static const deliverySheetBottomSpacer = 100.0;
  static const clientRideSearchDisabled = neutralGray;
  static const clientRideSearchButtonHeight = 56.0;
  static const clientRideSelectionCancelButtonHeight = 40.0;
  static const clientFoodOrderButtonTarget = 48.0;
  static const clientViewOrdersButtonHeight = 48.0;
  static const clientTrackingChatButtonHeight = 48.0;
  static const clientCardPaymentButtonHeight = 52.0;
  static const clientCancelTrackingButtonHeight = 48.0;
  static const clientRatingButtonHeight = 54.0;
  static const providerPassedPickupButtonHeight = 42.0;
  static const providerMissedPickupButtonHeight = 46.0;
  static const providerRideChatButtonHeight = 48.0;
  static const providerDeclineColor = appRed;
  static const providerDeclineBorder = appRed;
  static const providerMissedPickupColor = appRed;
  static const providerMissedPickupBorder = appRed;
  static const providerCancelRideColor = appRed;
  static const providerCancelRideBorder = appRed;
  static const providerCancelDialogColor = appRed;
  static const rideRatingStarSelected = Color(0xFFFFE600);
  static const rideRatingStarUnselected = Color(0xFF9AA0A6);
  static const rideStatusWhite = Colors.white;
  static const rideStatusWhite70 = Colors.white70;
  static const rideStatusWhite54 = Colors.white54;
  static const rideRatingTitleSize = 28.0;
  static const ridePinTextSize = 25.0;
  static const rideStarSize = 38.0;
  static const rideSosIconSize = 48.0;
  static const rideSosButtonHeight = 52.0;
  static const rideSecondaryButtonHeight = 48.0;
  static const ridePrimaryActionHeight = 54.0;
  static const rideStartPinButtonWidth = 132.0;
  static const rideStartPinButtonHeight = 60.0;
  static const rideStartPinButtonWidthLimit = 140.0;
  static const rideStartPinButtonMaxWidth = 140.0;
  static const rideStartPinButtonMinHeight = 68.0;
  static const rideStartPinButtonMaxHeight = 68.0;
  static const rideMapControlTarget = 48.0;
  static const rideMapControlOpacity = 0.96;
  static const rideMapOverlayMaxWidth = 240.0;
  static const rideSearchingMapHeight = 280.0;
  static const rideSummaryVehicleWidth = 58.0;
  static const rideSummaryVehicleHeight = 48.0;
  static const rideProgressPillRadius = radiusPill;
  static const rideProgressHeight = 7.0;
  static const rideProgressStrokeWidth = 2.5;
  static const rideRatingTouchTarget = 44.0;
  static const rideRatingIconSize = 38.0;
  static const ridePinSpacing = 4.0;
  static const rideRatingSpacing = 4.0;
  static const rideCancellationRadius = radiusLarge;
  static const rideSosButtonRadius = radiusButton;
  static const ridePrimaryActionRadius = radiusLarge;
  static const rideSecondaryActionRadius = radiusButton;
  static const rideSosButtonSide = BorderSide.none;
  static const rideMapOverlayElevation = 4.0;
  static const rideMapOverlayShadowBlur = 10.0;
  static const rideMapOverlayShadowOffset = Offset(0, 3);

  static ButtonStyle rideFareConfirmButtonStyle() => FilledButton.styleFrom(
    backgroundColor: primary,
    foregroundColor: background,
    minimumSize: const Size.fromHeight(buttonHeight),
  );

  static ButtonStyle rideSosSendButtonStyle() => ElevatedButton.styleFrom(
    backgroundColor: rideStatusWhite,
    foregroundColor: rideStatusError,
    minimumSize: const Size.fromHeight(rideSosButtonHeight),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(rideSosButtonRadius),
    ),
  );

  static ButtonStyle rideSosCancelButtonStyle() => OutlinedButton.styleFrom(
    foregroundColor: rideStatusWhite70,
    side: const BorderSide(color: rideStatusWhite54),
    minimumSize: const Size.fromHeight(rideSecondaryButtonHeight),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(rideSecondaryActionRadius),
    ),
  );

  static ButtonStyle rideSecondaryActionButtonStyle() =>
      OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(rideSecondaryButtonHeight),
      );

  static ButtonStyle rideCancelButtonStyle() => OutlinedButton.styleFrom(
    foregroundColor: rideStatusWhite,
    backgroundColor: primary,
    minimumSize: const Size.fromHeight(ridePrimaryActionHeight),
    side: const BorderSide(color: primary, width: 1.5),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(rideCancellationRadius),
    ),
  );

  static ButtonStyle ridePrimaryActionButtonStyle() => FilledButton.styleFrom(
    backgroundColor: primary,
    foregroundColor: rideStatusWhite,
    minimumSize: const Size.fromHeight(ridePrimaryActionHeight),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(ridePrimaryActionRadius),
    ),
  );

  static ButtonStyle rideErrorActionButtonStyle() => FilledButton.styleFrom(
    backgroundColor: error,
    foregroundColor: rideStatusWhite,
  );

  static ButtonStyle rideRetryCancelButtonStyle() => OutlinedButton.styleFrom(
    foregroundColor: primary,
    side: const BorderSide(color: primary, width: rideRetryCancelBorderWidth),
    minimumSize: const Size.fromHeight(rideSecondaryButtonHeight),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(rideSecondaryActionRadius),
    ),
  );

  static ButtonStyle rideRetryActionButtonStyle() => FilledButton.styleFrom(
    backgroundColor: primary,
    foregroundColor: rideStatusWhite,
    minimumSize: const Size.fromHeight(rideSecondaryButtonHeight),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(rideSecondaryActionRadius),
    ),
  );

  static ButtonStyle rideCancelDialogButtonStyle() => FilledButton.styleFrom(
    backgroundColor: error,
    foregroundColor: rideStatusWhite,
  );

  static ButtonStyle rideRatingSubmitButtonStyle() =>
      ridePrimaryActionButtonStyle();

  static ButtonStyle rideStartPinSubmitButtonStyle() => FilledButton.styleFrom(
    foregroundColor: rideStatusWhite,
    minimumSize: const Size(rideStartPinButtonWidth, rideStartPinButtonHeight),
    padding: const EdgeInsets.symmetric(horizontal: spacing8),
  );

  static ButtonStyle dangerTextButtonStyle(
    BuildContext context, {
    Size? minimumSize,
  }) => TextButton.styleFrom(
    foregroundColor: Theme.of(context).colorScheme.error,
    minimumSize: minimumSize,
  );

  static ButtonStyle clientRideSearchButtonStyle() => ElevatedButton.styleFrom(
    backgroundColor: primary,
    foregroundColor: background,
    disabledBackgroundColor: clientRideSearchDisabled,
    disabledForegroundColor: muted,
    minimumSize: const Size.fromHeight(clientRideSearchButtonHeight),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radiusLarge),
    ),
  );

  static ButtonStyle clientRideSelectionCancelButtonStyle() =>
      TextButton.styleFrom(
        foregroundColor: error,
        backgroundColor: Colors.transparent,
        minimumSize: const Size.fromHeight(
          clientRideSelectionCancelButtonHeight,
        ),
        padding: EdgeInsets.zero,
      );

  static ButtonStyle clientFoodOrderButtonStyle() => TextButton.styleFrom(
    foregroundColor: ink,
    backgroundColor: background,
    minimumSize: const Size(
      clientFoodOrderButtonTarget,
      clientFoodOrderButtonTarget,
    ),
    padding: const EdgeInsets.symmetric(horizontal: spacing12),
  );

  static ButtonStyle clientViewOrdersButtonStyle() => OutlinedButton.styleFrom(
    minimumSize: const Size.fromHeight(clientViewOrdersButtonHeight),
    foregroundColor: ink,
  );

  static ButtonStyle clientTrackingChatButtonStyle() =>
      ElevatedButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: background,
        minimumSize: const Size.fromHeight(clientTrackingChatButtonHeight),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusCardSmall),
        ),
      );

  static ButtonStyle clientCardPaymentButtonStyle() => FilledButton.styleFrom(
    minimumSize: const Size.fromHeight(clientCardPaymentButtonHeight),
    backgroundColor: primary,
    foregroundColor: background,
    disabledForegroundColor: background,
  );

  static ButtonStyle clientCancelTrackingButtonStyle() =>
      OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(clientCancelTrackingButtonHeight),
        foregroundColor: primary,
        side: const BorderSide(color: primary),
      );

  static ButtonStyle clientRatingButtonStyle() => ElevatedButton.styleFrom(
    minimumSize: const Size.fromHeight(clientRatingButtonHeight),
    backgroundColor: primary,
    foregroundColor: background,
  );

  static ButtonStyle clientCancelDialogButtonStyle() => FilledButton.styleFrom(
    backgroundColor: error,
    foregroundColor: background,
  );

  static ButtonStyle filledButtonStyle({
    Color? backgroundColor,
    Color? foregroundColor,
    Color? disabledBackgroundColor,
    Color? disabledForegroundColor,
    Color? shadowColor,
    Color? surfaceTintColor,
    double? elevation,
    TextStyle? textStyle,
    EdgeInsetsGeometry? padding,
    Size? minimumSize,
    Size? fixedSize,
    Size? maximumSize,
    BorderSide? side,
    OutlinedBorder? shape,
    VisualDensity? visualDensity,
    MaterialTapTargetSize? tapTargetSize,
    Duration? animationDuration,
    bool? enableFeedback,
    AlignmentGeometry? alignment,
  }) => FilledButton.styleFrom(
    backgroundColor: backgroundColor,
    foregroundColor: foregroundColor,
    disabledBackgroundColor: disabledBackgroundColor,
    disabledForegroundColor: disabledForegroundColor,
    shadowColor: shadowColor,
    surfaceTintColor: surfaceTintColor,
    elevation: elevation,
    textStyle: textStyle,
    padding: padding,
    minimumSize: minimumSize,
    fixedSize: fixedSize,
    maximumSize: maximumSize,
    side: side,
    shape: shape,
    visualDensity: visualDensity,
    tapTargetSize: tapTargetSize,
    animationDuration: animationDuration,
    enableFeedback: enableFeedback,
    alignment: alignment,
  );

  static ButtonStyle elevatedButtonStyle({
    Color? backgroundColor,
    Color? foregroundColor,
    Color? disabledBackgroundColor,
    Color? disabledForegroundColor,
    Color? shadowColor,
    Color? surfaceTintColor,
    double? elevation,
    TextStyle? textStyle,
    EdgeInsetsGeometry? padding,
    Size? minimumSize,
    Size? fixedSize,
    Size? maximumSize,
    BorderSide? side,
    OutlinedBorder? shape,
    VisualDensity? visualDensity,
    MaterialTapTargetSize? tapTargetSize,
    Duration? animationDuration,
    bool? enableFeedback,
    AlignmentGeometry? alignment,
  }) => ElevatedButton.styleFrom(
    backgroundColor: backgroundColor,
    foregroundColor: foregroundColor,
    disabledBackgroundColor: disabledBackgroundColor,
    disabledForegroundColor: disabledForegroundColor,
    shadowColor: shadowColor,
    surfaceTintColor: surfaceTintColor,
    elevation: elevation,
    textStyle: textStyle,
    padding: padding,
    minimumSize: minimumSize,
    fixedSize: fixedSize,
    maximumSize: maximumSize,
    side: side,
    shape: shape,
    visualDensity: visualDensity,
    tapTargetSize: tapTargetSize,
    animationDuration: animationDuration,
    enableFeedback: enableFeedback,
    alignment: alignment,
  );

  static ButtonStyle outlinedButtonStyle({
    Color? backgroundColor,
    Color? foregroundColor,
    Color? disabledForegroundColor,
    Color? shadowColor,
    Color? surfaceTintColor,
    double? elevation,
    TextStyle? textStyle,
    EdgeInsetsGeometry? padding,
    Size? minimumSize,
    Size? fixedSize,
    Size? maximumSize,
    BorderSide? side,
    OutlinedBorder? shape,
    VisualDensity? visualDensity,
    MaterialTapTargetSize? tapTargetSize,
    Duration? animationDuration,
    bool? enableFeedback,
    AlignmentGeometry? alignment,
  }) => OutlinedButton.styleFrom(
    backgroundColor: backgroundColor,
    foregroundColor: foregroundColor,
    disabledForegroundColor: disabledForegroundColor,
    shadowColor: shadowColor,
    surfaceTintColor: surfaceTintColor,
    elevation: elevation,
    textStyle: textStyle,
    padding: padding,
    minimumSize: minimumSize,
    fixedSize: fixedSize,
    maximumSize: maximumSize,
    side: side,
    shape: shape,
    visualDensity: visualDensity,
    tapTargetSize: tapTargetSize,
    animationDuration: animationDuration,
    enableFeedback: enableFeedback,
    alignment: alignment,
  );

  static ButtonStyle textButtonStyle({
    Color? foregroundColor,
    Color? disabledForegroundColor,
    Color? backgroundColor,
    Color? disabledBackgroundColor,
    Color? shadowColor,
    Color? surfaceTintColor,
    double? elevation,
    TextStyle? textStyle,
    EdgeInsetsGeometry? padding,
    Size? minimumSize,
    Size? fixedSize,
    Size? maximumSize,
    BorderSide? side,
    OutlinedBorder? shape,
    VisualDensity? visualDensity,
    MaterialTapTargetSize? tapTargetSize,
    Duration? animationDuration,
    bool? enableFeedback,
    AlignmentGeometry? alignment,
  }) => TextButton.styleFrom(
    foregroundColor: foregroundColor,
    disabledForegroundColor: disabledForegroundColor,
    backgroundColor: backgroundColor,
    disabledBackgroundColor: disabledBackgroundColor,
    shadowColor: shadowColor,
    surfaceTintColor: surfaceTintColor,
    elevation: elevation,
    textStyle: textStyle,
    padding: padding,
    minimumSize: minimumSize,
    fixedSize: fixedSize,
    maximumSize: maximumSize,
    side: side,
    shape: shape,
    visualDensity: visualDensity,
    tapTargetSize: tapTargetSize,
    animationDuration: animationDuration,
    enableFeedback: enableFeedback,
    alignment: alignment,
  );

  static ButtonStyle iconButtonStyle({
    Color? foregroundColor,
    Color? backgroundColor,
    Color? focusColor,
    Color? hoverColor,
    Color? highlightColor,
    Color? disabledForegroundColor,
    Color? disabledBackgroundColor,
    double? iconSize,
    Size? minimumSize,
    Size? fixedSize,
    Size? maximumSize,
    BorderSide? side,
    OutlinedBorder? shape,
    EdgeInsetsGeometry? padding,
    AlignmentGeometry? alignment,
    double? elevation,
    VisualDensity? visualDensity,
    bool? enableFeedback,
  }) => IconButton.styleFrom(
    foregroundColor: foregroundColor,
    backgroundColor: backgroundColor,
    focusColor: focusColor,
    hoverColor: hoverColor,
    highlightColor: highlightColor,
    disabledForegroundColor: disabledForegroundColor,
    disabledBackgroundColor: disabledBackgroundColor,
    iconSize: iconSize,
    minimumSize: minimumSize,
    fixedSize: fixedSize,
    maximumSize: maximumSize,
    side: side,
    shape: shape,
    padding: padding,
    alignment: alignment,
    elevation: elevation,
    visualDensity: visualDensity,
    enableFeedback: enableFeedback,
  );

  static ButtonStyle clientServiceProfessionalResetButtonStyle() =>
      TextButton.styleFrom(padding: EdgeInsets.zero);

  static ButtonStyle clientServiceProfessionalSubmitButtonStyle() =>
      FilledButton.styleFrom(
        minimumSize: Size(layoutSize0, layoutSize40),
        padding: EdgeInsets.symmetric(horizontal: spacing8),
      );

  static ButtonStyle clientRideRadarTabActionButtonStyle() =>
      TextButton.styleFrom(
        foregroundColor: ink,
        minimumSize: Size(controlTouchTarget, controlTouchTarget),
        padding: EdgeInsets.symmetric(horizontal: spacing14),
        tapTargetSize: MaterialTapTargetSize.padded,
      );

  static ButtonStyle clientRideStatusPaymentActionButtonStyle() =>
      OutlinedButton.styleFrom(
        backgroundColor: paletteTransparent,
        foregroundColor: primary,
        side: const BorderSide(color: primary, width: layoutSize1_5),
        minimumSize: Size.fromHeight(layoutSize54),
        textStyle: const TextStyle(
          fontSize: fontSizeTitle,
          fontWeight: fontWeightExtraBold,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
        ),
      );

  static ButtonStyle clientStoreOrdersPaymentActionButtonStyle() =>
      OutlinedButton.styleFrom(
        backgroundColor: paletteTransparent,
        foregroundColor: primary,
        side: const BorderSide(color: primary, width: layoutSize1_5),
        minimumSize: Size.fromHeight(layoutSize54),
        textStyle: const TextStyle(
          fontSize: fontSizeBody,
          fontWeight: fontWeightExtraBold,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
        ),
      );

  static ButtonStyle providerSocialNetworkPrimaryIconButtonStyle(
    BuildContext context,
  ) => IconButton.styleFrom(
    backgroundColor: Theme.of(context).colorScheme.primary,
    foregroundColor: Theme.of(context).colorScheme.onPrimary,
  );

  static ButtonStyle providerSocialNetworkErrorTextButtonStyle(
    BuildContext context,
  ) => TextButton.styleFrom(
    foregroundColor: Theme.of(context).colorScheme.error,
  );

  static ButtonStyle driverSocialStickerActionButtonStyle() =>
      IconButton.styleFrom(
        backgroundColor: driverSocialStickerSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
        ),
      );

  static ButtonStyle driverSocialAccentActionButtonStyle({
    required Color backgroundColor,
  }) => FilledButton.styleFrom(
    backgroundColor: backgroundColor,
    foregroundColor: paletteWhite,
    padding: const EdgeInsets.symmetric(
      horizontal: spacing18,
      vertical: spacing10,
    ),
    minimumSize: Size(layoutSize0, layoutSize40),
  );

  static ButtonStyle providerHomePrimaryActionButtonStyle() =>
      FilledButton.styleFrom(
        minimumSize: Size.fromHeight(controlTouchTarget),
        backgroundColor: primary,
        foregroundColor: paletteWhite,
      );

  static ButtonStyle earlyDropoffCancelButtonStyle() =>
      TextButton.styleFrom(minimumSize: Size(layoutSize0, layoutSize56));

  static ButtonStyle rideCancellationConfirmButtonStyle({
    required Color backgroundColor,
  }) => FilledButton.styleFrom(
    backgroundColor: backgroundColor,
    foregroundColor: paletteWhite,
    padding: const EdgeInsets.symmetric(
      horizontal: spacing4,
      vertical: spacing8,
    ),
  );

  static ButtonStyle rideCancellationDismissButtonStyle() =>
      TextButton.styleFrom(
        foregroundColor: appRed,
        minimumSize: Size.fromHeight(controlTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: spacing12,
          vertical: spacing8,
        ),
      );

  static ButtonStyle storeServiceRequestActionButtonStyle() =>
      IconButton.styleFrom(backgroundColor: paletteWhite);

  static ButtonStyle providerCashContinueButtonStyle() =>
      FilledButton.styleFrom(
        foregroundColor: background,
        disabledForegroundColor: background,
      );

  static ButtonStyle providerPassedPickupButtonStyle() =>
      OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(providerPassedPickupButtonHeight),
        foregroundColor: providerMissedPickupColor,
      );

  static ButtonStyle providerMissedPickupButtonStyle() =>
      OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(providerMissedPickupButtonHeight),
        foregroundColor: providerMissedPickupColor,
        side: const BorderSide(color: providerMissedPickupBorder),
      );

  static ButtonStyle providerDeclineOfferButtonStyle() =>
      OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: spacing4),
        foregroundColor: providerDeclineColor,
        side: const BorderSide(color: providerDeclineBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusCardSmall),
        ),
      );

  static ButtonStyle providerRideChatButtonStyle() => OutlinedButton.styleFrom(
    minimumSize: const Size.fromHeight(providerRideChatButtonHeight),
  );

  static ButtonStyle providerSimulateRouteButtonStyle() =>
      OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(providerMissedPickupButtonHeight),
        foregroundColor: DriverColors.ink,
        side: const BorderSide(color: DriverColors.inputBorder),
      );

  static ButtonStyle providerCancelRideButtonStyle() =>
      OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(providerMissedPickupButtonHeight),
        foregroundColor: providerCancelRideColor,
        side: const BorderSide(color: providerCancelRideBorder),
      );

  static ButtonStyle providerCancelRideDialogButtonStyle() =>
      FilledButton.styleFrom(backgroundColor: providerCancelDialogColor);

  static ButtonStyle deliveryDeclineOfferButtonStyle() =>
      OutlinedButton.styleFrom(
        foregroundColor: deliveryDecline,
        side: const BorderSide(color: deliveryDeclineBorder),
        minimumSize: const Size(
          deliveryDeclineOfferWidth,
          deliveryDeclineOfferHeight,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(deliveryDeclineBorderRadius),
        ),
      );

  static ButtonStyle deliveryAcceptInvitationButtonStyle() =>
      FilledButton.styleFrom(
        backgroundColor: deliveryAccept,
        foregroundColor: rideStatusWhite,
        minimumSize: const Size(0, deliveryAcceptButtonHeight),
      );

  static ButtonStyle deliveryOfferButtonStyle() => FilledButton.styleFrom(
    backgroundColor: DriverColors.primary,
    foregroundColor: rideStatusWhite,
    minimumSize: const Size(0, deliveryAcceptButtonHeight),
  );

  static const TextStyle deliveryActionTextStyle = TextStyle(
    fontWeight: deliveryActionTextWeight,
  );

  static Color swipeConfirmProgressColor(double progress, Color idleColor) {
    if (progress <= 0.5) {
      return Color.lerp(idleColor, swipeConfirmMidColor, progress * 2)!;
    }
    return Color.lerp(
      swipeConfirmMidColor,
      swipeConfirmDoneColor,
      (progress - 0.5) * 2,
    )!;
  }

  static Color swipeConfirmLabelColor(Color background) =>
      background.computeLuminance() < swipeConfirmLabelThreshold
      ? rideStatusWhite
      : rideCategoryPrimaryText;

  static const cardSurfaceSubtle = background;
  static const cardBorderSubtle = neutralGray;
  static const borderSoft = neutralGray;
  static const placeInk = Color(0xFF3F3F41);
  static const placeStrongInk = Color(0xFF20232B);
  static const placeMuted = Color(0xFF7A7676);
  static const placeSurface = neutralSurface;
  static const placeImageFallback = neutralSurface;
  static const placeAccent = Color(0xFF000000);
  static const rideStatusError = appRed;

  static const mapRouteColor = origem;
  static const mapActiveRouteColor = origem;
  static const mapRouteEndColor = destino;
  static const mapPickupRouteColor = destino;
  static const mapDestinationColor = mapRouteEndColor;
  static const mapToPassengerRouteColor = destino;
  static const mapPassengerTripRouteColor = destino;
  static const mapTrackingRouteColor = Color(0xFF2F6FE4);
  static const mapTrackingRouteWidth = 10.0;
  static const mapCompletedRouteColor = Color(0xFF9EA3A8);
  static const mapArrivalGuidanceColor = mapTrackingRouteColor;
  static const mapMarkerBackgroundColor = neutralGray;
  static const mapMarkerBorderColor = Color(0xFF202124);
  static const mapMarkerIconColor = Color(0xFF202124);
  static const mapVehicleFallbackColor = Color(0xFF252936);
  static const mapRouteBorderColor = Color(0xE6FFFFFF);
  static const mapExtraRouteBorderColor = Color(0x66FFFFFF);
  static const mapRouteWidth = 10.0;
  static const mapActiveRouteWidth = 7.0;
  static const mapProviderRouteWidth = 5.5;
  static const mapOfferToPassengerRouteWidth = 8.0;
  static const mapPinSize = 40.0;
  static const mapVehiclePinSize = 56.0;
  static const mapVehicleImageWidth = 32.0;
  static const mapVehicleImageHeight = 52.0;
  static const mapPulsingVehicleSize = 68.0;
  static const mapRouteBorderWidth = 2.0;
  static const mapNoRouteBorderColor = Color(0xE6FFFFFF);
  static const mapNoRouteBorderWidth = 2.0;
  static const mapMarkerBorderWidth = 2.0;
  static const mapWebMarkerBorderWidth = 3.0;
  static const mapMarkerSize = 28.0;
  static const mapVehicleMarkerSize = 56.0;
  static const mapVehicleMarkerOpacity = 0.70;
  static const mapMarkerOpacity = 0.95;
  static const mapMarkerIconSize = 16.0;
  static const mapVehicleIconWidth = 32.0;
  static const mapVehicleIconHeight = 52.0;
  static const mapShadowColor = Colors.black26;
  static const mapLocationPinWidth = 44.0;
  static const mapLocationPinHeight = 52.0;
  static const mapLocationPinIconSize = 28.0;
  static const mapPulseSize = 48.0;
  static const mapPulseColor = neutralGray;
  static const mapPulseFillOpacity = 0.32;
  static const mapPulseBorderColor = Colors.black;
  static const mapPulseBorderOpacity = 0.36;
  static const mapPulseBorderWidth = 1.5;
  static const mapPulseMinScale = 0.78;
  static const mapPulseScaleRange = 0.34;
  static const mapRouteAddressWidth = 220.0;
  static const mapRouteAddressHeight = 70.0;
  static const mapRouteAddressRadius = 10.0;
  static const mapRouteAddressHorizontalPadding = 10.0;
  static const mapRouteAddressVerticalPadding = 6.0;
  static const mapRouteAddressLabelGap = 8.0;
  static const mapRouteAddressTrailingGap = 4.0;
  static const mapRouteAddressPinGap = 2.0;
  static const mapRouteAddressDotSize = 8.0;
  static const mapRouteAddressPinSize = 12.0;
  static const mapRouteAddressPinBorderWidth = 2.0;
  static const mapRouteAddressLabelFontSize = 10.0;
  static const mapRouteAddressTextFontSize = 12.0;
  static const mapRouteAddressArrowSize = 16.0;
  static const mapRouteAddressShadowBlur = 6.0;
  static const mapPinShadowBlur = 4.0;
  static const mapboxStyle = String.fromEnvironment(
    'MAPBOX_STYLE',
    defaultValue: 'mapbox://styles/haxzie/cjxg35uth252i1cmu2r0gomx7',
  );
  static const mapFallbackTilesUrl =
      'https://a.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png';

  static String mapboxTilesUrl(String token) {
    final styleId = mapboxStyle.replaceFirst('mapbox://styles/', '');
    final id = styleId.isEmpty ? 'mapbox/light-v11' : styleId;
    return 'https://api.mapbox.com/styles/v1/$id'
        '/tiles/256/{z}/{x}/{y}@2x?access_token=$token';
  }

  static const systemUiOverlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: background,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarIconBrightness: Brightness.dark,
  );

  static SystemUiOverlayStyle systemUiOverlayStyleFor(
    AppAppearanceConfig config,
  ) {
    final darkBackground = config.background.computeLuminance() < 0.5;
    return SystemUiOverlayStyle(
      statusBarColor: config.background,
      systemNavigationBarColor: config.background,
      statusBarIconBrightness: darkBackground
          ? Brightness.light
          : Brightness.dark,
      statusBarBrightness: darkBackground ? Brightness.dark : Brightness.light,
      systemNavigationBarIconBrightness: darkBackground
          ? Brightness.light
          : Brightness.dark,
    );
  }

  static ThemeData buildTheme({
    Color? primaryColor,
    AppAppearanceConfig? appearance,
  }) {
    final config = appearance ?? AppAppearanceConfig.defaults('CLIENT');
    final isProvider = config.audience == 'PROVIDER';
    final themePrimary = primaryColor ?? config.primary;
    final onPrimary = themePrimary.computeLuminance() > 0.55
        ? Colors.black
        : Colors.white;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: themePrimary,
          brightness: Brightness.light,
          primary: themePrimary,
          onPrimary: onPrimary,
          secondary: isProvider ? config.text : config.muted,
          surface: config.surface,
          onSurface: config.text,
          onSurfaceVariant: config.muted,
          error: error,
          onError: Colors.white,
        ).copyWith(
          primaryContainer: isProvider ? config.surface : null,
          onPrimaryContainer: isProvider ? config.text : null,
          secondary: isProvider ? config.text : null,
          onSecondary: isProvider ? Colors.white : null,
          secondaryContainer: isProvider ? config.surface : null,
          onSecondaryContainer: isProvider ? config.text : null,
          tertiary: isProvider ? config.text : null,
          onTertiary: isProvider ? Colors.white : null,
          tertiaryContainer: isProvider ? config.surface : null,
          onTertiaryContainer: isProvider ? config.text : null,
          surface: isProvider ? config.surface : null,
          surfaceContainerLowest: isProvider ? config.surface : null,
          surfaceContainerLow: isProvider ? config.surface : null,
          surfaceContainer: isProvider ? config.surface : null,
          surfaceContainerHigh: isProvider ? config.surface : null,
          surfaceContainerHighest: isProvider ? config.surface : null,
          outline: config.border,
          outlineVariant: config.border,
        );

    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      textTheme: Typography.material2021().black.apply(
        bodyColor: config.text,
        displayColor: config.text,
      ),
      colorScheme: scheme,
      scaffoldBackgroundColor: config.background,
      dialogTheme: DialogThemeData(
        backgroundColor: config.surface,
        surfaceTintColor: config.surface,
        alignment: Alignment.center,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            isProvider ? config.cardRadius : 0,
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: config.surface,
        modalBackgroundColor: config.surface,
        surfaceTintColor: config.surface,
        shape: isProvider
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(config.cardRadius),
                ),
              )
            : const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        clipBehavior: Clip.antiAlias,
      ),
      cardTheme: CardThemeData(
        color: config.surface,
        elevation: isProvider ? 1.5 : 0,
        shadowColor: isProvider ? const Color(0x160B1C30) : Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(config.cardRadius),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: config.surface,
        indicatorColor: isProvider
            ? Colors.transparent
            : themePrimary.withValues(alpha: 0.12),
        elevation: 0,
        height: 72,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontSize: fontSizeCaption,
            fontWeight: FontWeight.w700,
            color: config.muted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          return IconThemeData(
            color: states.contains(WidgetState.selected) ? themePrimary : muted,
            size: iconMedium,
          );
        }),
      ),
      iconTheme: IconThemeData(color: config.text, size: iconMedium),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: config.text,
        elevation: 0,
        centerTitle: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: config.surface,
        labelStyle: TextStyle(color: config.muted, fontWeight: FontWeight.w600),
        hintStyle: TextStyle(color: config.muted.withValues(alpha: 0.72)),
        prefixIconColor: themePrimary,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: spacing20,
          vertical: spacing18,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(config.inputRadius),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(config.inputRadius),
          borderSide: BorderSide(color: config.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(config.inputRadius),
          borderSide: BorderSide(color: themePrimary, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: themePrimary,
          foregroundColor: onPrimary,
          minimumSize: Size.fromHeight(config.buttonHeight),
          elevation: 1,
          shadowColor: const Color(0x33000000),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(config.buttonRadius),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: fontSizeBodyLarge,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: themePrimary,
          foregroundColor: onPrimary,
          minimumSize: Size.fromHeight(config.buttonHeight),
          elevation: 1,
          shadowColor: const Color(0x33000000),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(config.buttonRadius),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: fontSizeBodyLarge,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: themePrimary,
          side: BorderSide(color: themePrimary),
          minimumSize: Size.fromHeight(config.buttonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(config.buttonRadius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: themePrimary,
          minimumSize: const Size(0, controlTouchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(config.buttonRadius),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: themePrimary,
          minimumSize: const Size(controlTouchTarget, controlTouchTarget),
          shape: const CircleBorder(),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: themePrimary,
        foregroundColor: onPrimary,
      ),
      extensions: [AppAppearanceTokens(config)],
    );
  }

  static ThemeData applyDriverTheme(ThemeData base) {
    final configured = base.extension<AppAppearanceTokens>()?.appearance;
    final configuredProvider =
        configured != null && configured.audience == 'PROVIDER'
        ? configured
        : AppAppearanceConfig.defaults('PROVIDER');
    final driverAppearance = AppAppearanceConfig(
      audience: 'PROVIDER',
      primary: AppAppearance.providerPrimary,
      background: AppAppearance.providerBackground,
      surface: AppAppearance.surface,
      text: AppAppearance.ink,
      muted: AppAppearance.providerMuted,
      border: AppAppearance.providerBorder,
      buttonRadius: configuredProvider.buttonRadius,
      cardRadius: configuredProvider.cardRadius,
      inputRadius: configuredProvider.inputRadius,
      buttonHeight: configuredProvider.buttonHeight,
    );
    final inheritedExtensions = base.extensions.values
        .where(
          (extension) =>
              extension is! ProviderThemeTokens &&
              extension is! AppAppearanceTokens,
        )
        .toList();
    return AppAppearance.buildTheme(appearance: driverAppearance).copyWith(
      extensions: [
        ...inheritedExtensions,
        AppAppearanceTokens(driverAppearance),
        const ProviderThemeTokens(),
      ],
    );
  }
}

class AppAppearanceTokens extends ThemeExtension<AppAppearanceTokens> {
  const AppAppearanceTokens(this.appearance);

  final AppAppearanceConfig appearance;

  @override
  AppAppearanceTokens copyWith({AppAppearanceConfig? appearance}) =>
      AppAppearanceTokens(appearance ?? this.appearance);

  @override
  AppAppearanceTokens lerp(
    covariant ThemeExtension<AppAppearanceTokens>? other,
    double t,
  ) {
    if (other is! AppAppearanceTokens) return this;
    return t < 0.5 ? this : other;
  }
}

/// Compatibility names used by existing widgets; edit AppAppearance above.
abstract final class AppThemeConfig {
  static const background = AppAppearance.background;
  static const surfaceLow = AppAppearance.surfaceLow;
  static const surface = AppAppearance.surface;
  static const surfaceHigh = AppAppearance.surfaceHigh;
  static const inputBackground = AppAppearance.inputBackground;
  static const inputBorder = AppAppearance.inputBorder;
  static const radiusInput = AppAppearance.radiusInput;
  static const radiusButton = AppAppearance.radiusButton;
  static const radiusCard = AppAppearance.radiusCard;
  static const buttonHeight = AppAppearance.buttonHeight;
  static const iconSmall = AppAppearance.iconSmall;
  static const iconMedium = AppAppearance.iconMedium;
  static const iconLarge = AppAppearance.iconLarge;
  static const ink = AppAppearance.ink;
  static const inkDim = AppAppearance.inkDim;
  static const muted = AppAppearance.muted;
  static const primary = AppAppearance.primary;
  static const primaryDim = AppAppearance.primaryDim;
  static const secondary = AppAppearance.secondary;
  static const socialGoogle = AppAppearance.socialGoogle;
  static const socialApple = AppAppearance.socialApple;
  static const accent = AppAppearance.accent;
  static const error = AppAppearance.error;
  static const errorSurface = AppAppearance.errorSurface;
  static const positive = AppAppearance.positive;
  static const positiveSurface = AppAppearance.positiveSurface;
  static const warning = AppAppearance.warning;
  static const warningSurface = AppAppearance.warningSurface;
}

abstract final class BrandColors {
  static const background = AppAppearance.background;
  static const surfaceLow = AppAppearance.surfaceLow;
  static const surface = AppAppearance.surface;
  static const surfaceHigh = AppAppearance.surfaceHigh;
  static const inputBackground = AppAppearance.inputBackground;
  static const inputBorder = AppAppearance.inputBorder;
  static const radiusInput = AppAppearance.radiusInput;
  static const radiusButton = AppAppearance.radiusButton;
  static const radiusCard = AppAppearance.radiusCard;
  static const buttonHeight = AppAppearance.buttonHeight;
  static const iconSmall = AppAppearance.iconSmall;
  static const iconMedium = AppAppearance.iconMedium;
  static const iconLarge = AppAppearance.iconLarge;
  static const ink = AppAppearance.ink;
  static const muted = AppAppearance.muted;
  static const primary = AppAppearance.primary;
  static const secondary = AppAppearance.secondary;
  static const socialGoogle = AppAppearance.socialGoogle;
  static const socialApple = AppAppearance.socialApple;
  static const accent = AppAppearance.accent;
  static const error = AppAppearance.error;
  static const errorSurface = AppAppearance.errorSurface;
  static const success = AppAppearance.positive;
  static const positive = AppAppearance.positive;
  static const primaryContainer = DriverColors.primaryContainer;
  static const warning = AppAppearance.warning;
}

abstract final class DriverColors {
  static const background = AppAppearance.providerBackground;
  static const surfaceLow = AppAppearance.surfaceLow;
  static const surface = AppAppearance.surface;
  static const surfaceHigh = AppAppearance.surfaceHigh;
  static const inputBackground = AppAppearance.inputBackground;
  static const inputBorder = AppAppearance.inputBorder;
  static const radiusInput = AppAppearance.radiusInput;
  static const radiusButton = AppAppearance.radiusButton;
  static const radiusCard = AppAppearance.radiusCard;
  static const buttonHeight = AppAppearance.buttonHeight;
  static const iconSmall = AppAppearance.iconSmall;
  static const iconMedium = AppAppearance.iconMedium;
  static const iconLarge = AppAppearance.iconLarge;
  static const ink = AppAppearance.ink;
  static const muted = AppAppearance.muted;
  static const primary = AppAppearance.providerPrimary;
  static const primaryContainer = AppAppearance.providerBackground;
  static const secondary = AppAppearance.secondary;
  static const socialGoogle = AppAppearance.socialGoogle;
  static const socialApple = AppAppearance.socialApple;
  static const accent = AppAppearance.providerPrimary;
  static const error = AppAppearance.error;
  static const errorSurface = AppAppearance.errorSurface;
  static const success = AppAppearance.positive;
  static const positive = AppAppearance.positive;
  static const successContainer = AppAppearance.positiveSurface;
  static const warning = AppAppearance.warning;
  static const warningSurface = AppAppearance.warningSurface;
}

class ProviderThemeTokens extends ThemeExtension<ProviderThemeTokens> {
  const ProviderThemeTokens({
    this.primary = DriverColors.primary,
    this.surface = DriverColors.surfaceLow,
    this.ink = DriverColors.ink,
    this.muted = DriverColors.muted,
    this.cardRadius = DriverColors.radiusCard,
  });

  final Color primary;
  final Color surface;
  final Color ink;
  final Color muted;
  final double cardRadius;

  @override
  ProviderThemeTokens copyWith({
    Color? primary,
    Color? surface,
    Color? ink,
    Color? muted,
    double? cardRadius,
  }) {
    return ProviderThemeTokens(
      primary: primary ?? this.primary,
      surface: surface ?? this.surface,
      ink: ink ?? this.ink,
      muted: muted ?? this.muted,
      cardRadius: cardRadius ?? this.cardRadius,
    );
  }

  @override
  ProviderThemeTokens lerp(
    covariant ThemeExtension<ProviderThemeTokens>? other,
    double t,
  ) {
    if (other is! ProviderThemeTokens) return this;
    return ProviderThemeTokens(
      primary: Color.lerp(primary, other.primary, t) ?? primary,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      ink: Color.lerp(ink, other.ink, t) ?? ink,
      muted: Color.lerp(muted, other.muted, t) ?? muted,
      cardRadius: cardRadius + (other.cardRadius - cardRadius) * t,
    );
  }
}

class ProviderTheme extends StatelessWidget {
  const ProviderTheme({super.key, required this.child});

  final Widget child;

  static ThemeData applyTo(ThemeData base) =>
      AppAppearance.applyDriverTheme(base);

  @override
  Widget build(BuildContext context) {
    return Theme(data: applyTo(Theme.of(context)), child: child);
  }
}

ThemeData buildBrandTheme() => AppAppearance.buildTheme();

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 56.0 : 340.0;
    return RemoteAssetImage(
      assetPath: 'assets/branding/killpy_full_logo.webp',
      width: size,
      height: compact ? size : 320,
      fit: BoxFit.contain,
      semanticLabel: 'Marca Keep com símbolos de transporte, compras e loja',
    );
  }
}

class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppAppearance.spacing16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final providerTokens = Theme.of(context).extension<ProviderThemeTokens>();
    final radius = providerTokens?.cardRadius ?? AppAppearance.radiusCard;
    final borderColor = providerTokens == null
        ? AppAppearance.inputBorder
        : AppAppearance.providerBorder;
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: providerTokens?.surface ?? BrandColors.surface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: borderColor),
          boxShadow: const [AppAppearance.componentShadow13],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ),
    );
  }
}

class CancelActionLabel extends StatelessWidget {
  const CancelActionLabel(
    this.text, {
    super.key,
    this.color = AppAppearance.error,
  });

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(color: color));
}

/// Shared design tokens for conversation screens and message bubbles.
abstract final class ConversationAppearance {
  static const space4 = AppAppearance.spacing4;
  static const space6 = AppAppearance.spacing6;
  static const space8 = AppAppearance.spacing8;
  static const space10 = AppAppearance.spacing10;
  static const space12 = AppAppearance.spacing12;
  static const space24 = AppAppearance.spacing24;
  static const touchTargetSize = 48.0;
  static const touchTargetMinimum = 44.0;
  static const audioPlayerWidth = 230.0;
  static const videoPlayerWidth = 240.0;
  static const mediaPlaceholderWidth = 220.0;
  static const mediaPlaceholderHeight = 140.0;
  static const imagePreviewWidth = 240.0;
  static const imagePlaceholderIconSize = 48.0;
  static const progressStrokeWidth = 2.0;
  static const onlineIndicatorSize = 12.0;
  static const messageStatusIconSize = 15.0;
  static const chatImageMaxWidthFactor = 0.78;

  static const background = AppAppearance.background;
  static const surface = AppAppearance.surface;
  static const primary = AppAppearance.primary;
  static const primarySoft = AppAppearance.foodPrimarySurface;
  static const ink = AppAppearance.ink;
  static const muted = AppAppearance.muted;
  static const border = AppAppearance.inputBorder;
  static const danger = AppAppearance.appRed;
  static const online = AppAppearance.positive;
  static const onlineStrong = AppAppearance.positive;
  static const strongWeight = AppAppearance.fontWeightBold;
  static const mediumWeight = AppAppearance.fontWeightMedium;
  static const normalWeight = AppAppearance.fontWeightRegular;
  static const iconSmall = AppAppearance.iconSmall;
  static const actionIconSize = 18.0;
  static const defaultInputRadius = AppAppearance.radiusInput;
  static const conversationAvatarRadius = 21.0;
  static const listItemRadius = AppAppearance.radiusMedium;
  static const avatarOnlineSize = 13.0;
  static const avatarOnlineBorderWidth = 2.0;
  static const avatarPlainInset = 1.0;
  static const chatBubbleMargin = EdgeInsets.symmetric(
    vertical: AppAppearance.spacing4,
    horizontal: AppAppearance.spacing10,
  );
  static const chatInputPadding = EdgeInsets.symmetric(
    horizontal: AppAppearance.spacing16,
    vertical: AppAppearance.spacing12,
  );
  static const chatMediaActionConstraints = BoxConstraints(
    minWidth: touchTargetMinimum,
    minHeight: touchTargetMinimum,
  );
  static const chatActionConstraints = BoxConstraints(
    minWidth: touchTargetSize,
    minHeight: touchTargetSize,
  );
  static const avatarShadow = BoxShadow(
    color: AppAppearance.color140B1C30,
    blurRadius: 7,
    offset: Offset(0, 2),
  );
  static const messageBackground = AppAppearance.surface;
  static const messageText = AppAppearance.ink;
  static const messageMeta = Colors.black54;
  static const unreadIncomingBubble = AppAppearance.positive;

  static ThemeData apply(ThemeData base) {
    final theme = AppAppearance.applyDriverTheme(base);
    final scheme = theme.colorScheme.copyWith(
      primary: primary,
      onPrimary: AppAppearance.freshBuyerOnBrand,
      primaryContainer: primarySoft,
      onPrimaryContainer: ink,
      secondary: primary,
      surface: surface,
    );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
    );
    final buttonTextStyle = const TextStyle(
      fontFamily: AppAppearance.fontFamily,
      fontWeight: AppAppearance.fontWeightBold,
      fontSize: AppAppearance.fontSizeBodyLarge,
    );
    final buttonStyle = FilledButton.styleFrom(
      backgroundColor: primary,
      foregroundColor: AppAppearance.freshBuyerOnBrand,
      minimumSize: const Size(48, AppAppearance.buttonHeight),
      shape: buttonShape,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      textStyle: buttonTextStyle,
    );
    final roundedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
      borderSide: const BorderSide(color: border),
    );
    return theme.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      dividerColor: border,
      textTheme: theme.textTheme.apply(
        fontFamily: AppAppearance.fontFamily,
        bodyColor: ink,
        displayColor: ink,
      ),
      appBarTheme: theme.appBarTheme.copyWith(
        backgroundColor: background,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: theme.cardTheme.copyWith(
        color: surface,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: theme.cardTheme.shape,
      ),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: surface,
        border: roundedBorder,
        enabledBorder: roundedBorder,
        focusedBorder: roundedBorder.copyWith(
          borderSide: const BorderSide(
            color: primary,
            width: AppAppearance.freshBuyerFocusedInputBorderWidth,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: buttonStyle),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: AppAppearance.freshBuyerOnBrand,
          disabledBackgroundColor: AppAppearance.neutralGray,
          disabledForegroundColor: muted,
          minimumSize: const Size(48, AppAppearance.buttonHeight),
          shape: buttonShape,
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          textStyle: buttonTextStyle,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(48, AppAppearance.buttonHeight),
          shape: buttonShape,
          side: const BorderSide(color: border),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(48, AppAppearance.layoutSize48),
          shape: buttonShape,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? primary : surface,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppAppearance.freshBuyerOnBrand
                : ink,
          ),
          side: const WidgetStatePropertyAll(BorderSide(color: border)),
          minimumSize: const WidgetStatePropertyAll(
            Size(48, AppAppearance.buttonHeight),
          ),
          shape: WidgetStatePropertyAll(buttonShape),
        ),
      ),
      navigationBarTheme: theme.navigationBarTheme.copyWith(
        backgroundColor: surface,
        indicatorColor: primarySoft,
        elevation: 0,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected) ? primary : muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.selected) ? primary : muted,
            fontWeight: states.contains(WidgetState.selected)
                ? AppAppearance.fontWeightBold
                : AppAppearance.fontWeightMedium,
          ),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: primary),
    );
  }
}

abstract final class StorefrontTheme {
  static const ink = AppAppearance.storefrontInk;
  static const muted = AppAppearance.storefrontMuted;
  static const canvas = AppAppearance.storefrontCanvas;
  static const surface = AppAppearance.storefrontSurface;
  static const subtle = AppAppearance.storefrontSubtle;
  static const border = AppAppearance.storefrontBorder;

  static Widget wrap(BuildContext context, Widget child) =>
      Theme(data: themeFor(Theme.of(context)), child: child);

  static ThemeData themeFor(ThemeData base) {
    final scheme = base.colorScheme.copyWith(
      brightness: Brightness.light,
      primary: ink,
      onPrimary: canvas,
      primaryContainer: subtle,
      onPrimaryContainer: ink,
      secondary: muted,
      onSecondary: canvas,
      secondaryContainer: subtle,
      onSecondaryContainer: ink,
      surface: surface,
      onSurface: ink,
      onSurfaceVariant: muted,
      outline: border,
    );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppAppearance.storefrontButtonRadius),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppAppearance.storefrontInputRadius),
      borderSide: const BorderSide(
        color: border,
        width: AppAppearance.storefrontCardBorderWidth,
      ),
    );

    return base.copyWith(
      colorScheme: scheme,
      canvasColor: canvas,
      scaffoldBackgroundColor: canvas,
      dividerColor: border,
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      iconTheme: const IconThemeData(color: ink),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: canvas,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      cardTheme: base.cardTheme.copyWith(
        color: surface,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            AppAppearance.storefrontCardRadius,
          ),
          side: const BorderSide(
            color: border,
            width: AppAppearance.storefrontCardBorderWidth,
          ),
        ),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: surface,
        labelStyle: const TextStyle(color: ink),
        hintStyle: const TextStyle(color: muted),
        enabledBorder: fieldBorder,
        border: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: const BorderSide(
            color: ink,
            width: AppAppearance.storefrontFocusBorderWidth,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: ink,
          foregroundColor: canvas,
          disabledBackgroundColor: subtle,
          disabledForegroundColor: muted,
          minimumSize: const Size(0, AppAppearance.storefrontButtonHeight),
          elevation: 0,
          shape: buttonShape,
          textStyle: const TextStyle(
            fontSize: AppAppearance.storefrontButtonFontSize,
            fontWeight: AppAppearance.storefrontButtonFontWeight,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ink,
          foregroundColor: canvas,
          minimumSize: const Size(0, AppAppearance.storefrontButtonHeight),
          shape: buttonShape,
          textStyle: const TextStyle(
            fontSize: AppAppearance.storefrontButtonFontSize,
            fontWeight: AppAppearance.storefrontButtonFontWeight,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          minimumSize: const Size(
            0,
            AppAppearance.storefrontOutlinedButtonHeight,
          ),
          side: const BorderSide(
            color: border,
            width: AppAppearance.storefrontCardBorderWidth,
          ),
          shape: buttonShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: ink),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: ink,
          minimumSize: const Size(
            AppAppearance.storefrontIconButtonTarget,
            AppAppearance.storefrontIconButtonTarget,
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: surface,
        selectedColor: ink,
        disabledColor: subtle,
        checkmarkColor: canvas,
        side: const BorderSide(color: border),
        labelStyle: const TextStyle(color: ink),
        secondaryLabelStyle: const TextStyle(color: canvas),
        shape: const StadiumBorder(),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? ink : surface,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? canvas : ink,
          ),
          side: const WidgetStatePropertyAll(BorderSide(color: border)),
          minimumSize: const WidgetStatePropertyAll(
            Size(0, AppAppearance.storefrontOutlinedButtonHeight),
          ),
          shape: WidgetStatePropertyAll(buttonShape),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? ink : surface,
        ),
        checkColor: const WidgetStatePropertyAll(canvas),
        side: const BorderSide(color: muted),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            AppAppearance.storefrontCheckboxRadius,
          ),
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? ink : muted,
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: ink),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: TextStyle(color: canvas),
      ),
    );
  }
}

abstract final class FreshBuyerStorefrontTheme {
  static const brand = AppAppearance.freshBuyerBrand;
  static const profileTabSelected = AppAppearance.freshBuyerProfileTabSelected;
  static const pharmacyAction = AppAppearance.freshBuyerPharmacyAction;
  static const pharmacySurface = AppAppearance.freshBuyerPharmacySurface;
  static const pharmacyBorder = AppAppearance.freshBuyerPharmacyBorder;
  static const ink = AppAppearance.freshBuyerInk;
  static const muted = AppAppearance.freshBuyerMuted;
  static const surface = AppAppearance.freshBuyerSurface;
  static const card = AppAppearance.freshBuyerCard;
  static const canvas = AppAppearance.freshBuyerCanvas;
  static const border = AppAppearance.freshBuyerBorder;
  static const positive = AppAppearance.freshBuyerPositive;
  static const positiveSurface = AppAppearance.freshBuyerPositiveSurface;

  static bool isPharmacyType(String? type) {
    final normalized = (type ?? '').trim().toLowerCase().replaceAll(
      RegExp(r'[\s-]+'),
      '_',
    );
    return normalized.contains('pharmac') ||
        normalized.contains('drugstore') ||
        normalized.contains('health') ||
        normalized.contains('saúde') ||
        normalized.contains('saude') ||
        normalized.contains('farmácia') ||
        normalized.contains('farmacia') ||
        normalized.contains('drogaria');
  }

  static Color storeTypeColor(String? type) {
    final normalized = (type ?? '').trim().toLowerCase().replaceAll(
      RegExp(r'[\s-]+'),
      '_',
    );
    if (isPharmacyType(type)) return AppAppearance.freshBuyerPharmacy;
    if (normalized.contains('market') ||
        normalized.contains('grocery') ||
        normalized.contains('supermarket') ||
        normalized.contains('convenience') ||
        normalized.contains('mercado') ||
        normalized.contains('mercearia') ||
        normalized.contains('alimentos')) {
      return AppAppearance.freshBuyerMarket;
    }
    if (normalized.contains('food') ||
        normalized.contains('restaurant') ||
        normalized.contains('restaurante')) {
      return AppAppearance.freshBuyerFood;
    }
    if (normalized.contains('pet')) return AppAppearance.freshBuyerPet;
    if (normalized.contains('fuel') ||
        normalized.contains('posto') ||
        normalized.contains('gas_station')) {
      return AppAppearance.freshBuyerMarket;
    }
    return AppAppearance.freshBuyerDefaultStore;
  }

  static Color storeBrandColor({String? storeType, String? brandColor}) {
    if (!isPharmacyType(storeType)) return colorFromHex(brandColor);
    final hasValidBrandColor =
        brandColor != null && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(brandColor);
    if (!hasValidBrandColor ||
        colorFromHex(brandColor) == AppAppearance.freshBuyerBrand) {
      return AppAppearance.freshBuyerPharmacyAction;
    }
    return colorFromHex(brandColor);
  }

  static Color colorFromHex(String? value) {
    if (value == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
      return AppAppearance.freshBuyerBrand;
    }
    final rgb = int.tryParse(value.substring(1), radix: 16);
    return rgb == null
        ? AppAppearance.freshBuyerBrand
        : Color(0xFF000000 | rgb);
  }

  static ThemeData data(
    BuildContext context, {
    String? brandColor,
    String? storeType,
  }) {
    final base = Theme.of(context);
    final primary = storeBrandColor(
      storeType: storeType,
      brandColor: brandColor,
    );
    final onPrimary =
        isPharmacyType(storeType) &&
            primary == AppAppearance.freshBuyerPharmacyAction
        ? AppAppearance.paletteWhite
        : AppAppearance.freshBuyerOnBrand;
    final colorScheme = base.colorScheme.copyWith(
      primary: primary,
      onPrimary: onPrimary,
      secondary: primary,
      surface: surface,
    );
    final roundedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppAppearance.freshBuyerInputRadius),
      borderSide: const BorderSide(
        color: border,
        width: AppAppearance.freshBuyerInputBorderWidth,
      ),
    );

    return base.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: surface,
      canvasColor: surface,
      dividerColor: border,
      textTheme: base.textTheme.apply(
        fontFamily: AppAppearance.freshBuyerFontFamily,
        bodyColor: ink,
        displayColor: ink,
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: surface,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: base.cardTheme.copyWith(
        color: card,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            AppAppearance.freshBuyerCardRadius,
          ),
          side: const BorderSide(
            color: border,
            width: AppAppearance.freshBuyerCardBorderWidth,
          ),
        ),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: canvas,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppAppearance.spacing18,
          vertical: AppAppearance.spacing16,
        ),
        border: roundedBorder,
        enabledBorder: roundedBorder,
        focusedBorder: roundedBorder,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          minimumSize: const Size(48, AppAppearance.freshBuyerButtonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(
              AppAppearance.freshBuyerButtonRadius,
            ),
          ),
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          textStyle: const TextStyle(
            fontFamily: AppAppearance.freshBuyerFontFamily,
            fontWeight: AppAppearance.freshBuyerButtonFontWeight,
            fontSize: AppAppearance.freshBuyerButtonFontSize,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          minimumSize: const Size(48, AppAppearance.freshBuyerButtonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(
              AppAppearance.freshBuyerButtonRadius,
            ),
          ),
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          textStyle: const TextStyle(
            fontFamily: AppAppearance.freshBuyerFontFamily,
            fontWeight: AppAppearance.freshBuyerButtonFontWeight,
            fontSize: AppAppearance.freshBuyerButtonFontSize,
          ),
        ),
      ),
    );
  }

  static Widget wrap(
    BuildContext context,
    Widget child, {
    String? brandColor,
    String? storeType,
  }) => Theme(
    data: data(context, brandColor: brandColor, storeType: storeType),
    child: child,
  );
}
