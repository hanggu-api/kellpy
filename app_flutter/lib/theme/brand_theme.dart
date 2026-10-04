import 'package:flutter/material.dart';
import 'app_theme_config.dart';

abstract final class BrandColors {
  static const background = AppThemeConfig.background;
  static const surfaceLow = AppThemeConfig.surfaceLow;
  static const surface = AppThemeConfig.surface;
  static const surfaceHigh = AppThemeConfig.surfaceHigh;
  static const inputBackground = AppThemeConfig.inputBackground;
  static const inputBorder = AppThemeConfig.inputBorder;
  static const radiusInput = AppThemeConfig.radiusInput;
  static const radiusButton = AppThemeConfig.radiusButton;
  static const radiusCard = AppThemeConfig.radiusCard;
  static const buttonHeight = AppThemeConfig.buttonHeight;
  static const iconSmall = AppThemeConfig.iconSmall;
  static const iconMedium = AppThemeConfig.iconMedium;
  static const iconLarge = AppThemeConfig.iconLarge;
  static const ink = AppThemeConfig.ink;
  static const muted = AppThemeConfig.muted;
  static const primary = AppThemeConfig.primary;
  static const primaryContainer = AppThemeConfig.primaryContainer;
  static const secondary = AppThemeConfig.secondary;
  static const socialGoogle = AppThemeConfig.socialGoogle;
  static const socialApple = AppThemeConfig.socialApple;
  static const accent = AppThemeConfig.accent;
  static const error = AppThemeConfig.error;
  static const errorSurface = AppThemeConfig.errorSurface;
  static const success = AppThemeConfig.success;
  static const positive = AppThemeConfig.positive;
  static const successContainer = AppThemeConfig.successContainer;
  static const warning = AppThemeConfig.warning;
}

ThemeData buildBrandTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: BrandColors.primary,
    brightness: Brightness.light,
    primary: BrandColors.primary,
    onPrimary: Colors.white,
    secondary: BrandColors.secondary,
    surface: BrandColors.background,
  );

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Roboto',
    colorScheme: scheme,
    scaffoldBackgroundColor: BrandColors.background,
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BrandColors.radiusCard),
      ),
    ),
    cardTheme: CardThemeData(
      color: BrandColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BrandColors.radiusCard),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: BrandColors.surface,
      indicatorColor: BrandColors.primary.withValues(alpha: 0.12),
      elevation: 0,
      height: 72,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: BrandColors.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        return IconThemeData(
          color: states.contains(WidgetState.selected)
              ? BrandColors.primary
              : BrandColors.muted,
          size: BrandColors.iconMedium,
        );
      }),
    ),
    iconTheme: const IconThemeData(
      color: BrandColors.ink,
      size: BrandColors.iconMedium,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: BrandColors.ink,
      elevation: 0,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: BrandColors.inputBackground,
      labelStyle: const TextStyle(
        color: BrandColors.muted,
        fontWeight: FontWeight.w600,
      ),
      hintStyle: const TextStyle(color: Color(0xFF9E9EA0)),
      prefixIconColor: BrandColors.primary,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BrandColors.radiusInput),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BrandColors.radiusInput),
        borderSide: const BorderSide(color: BrandColors.inputBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BrandColors.radiusInput),
        borderSide: const BorderSide(color: BrandColors.primary, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: BrandColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(BrandColors.buttonHeight),
        elevation: 1,
        shadowColor: const Color(0x33000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BrandColors.radiusButton),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: BrandColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(BrandColors.buttonHeight),
        elevation: 1,
        shadowColor: const Color(0x33000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BrandColors.radiusButton),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
    ),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 42.0 : 56.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(compact ? 14 : 20),
            color: BrandColors.primary,
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Icon(
            Icons.directions_car_filled_rounded,
            color: Colors.white,
            size: compact ? 26 : 34,
          ),
        ),
        if (!compact) ...[
          const SizedBox(width: 12),
          const Text.rich(
            TextSpan(
              text: 'Velo',
              style: TextStyle(
                color: BrandColors.primary,
                fontSize: 30,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.8,
              ),
              children: [
                TextSpan(
                  text: 'Direto',
                  style: TextStyle(
                    color: BrandColors.secondary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: BrandColors.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.white.withValues(alpha: 0.9)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x140B1C30),
              blurRadius: 26,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}
