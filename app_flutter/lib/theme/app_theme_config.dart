import 'package:flutter/material.dart';

/// Tokens visuais compartilhados por passageiros, motoristas e fluxos públicos.
abstract final class AppThemeConfig {
  static const background = Color(0xFFF7F8FC);
  static const surfaceLow = Color(0xFFF0F0F0);
  static const surface = Colors.white;
  static const surfaceHigh = Color(0xFFE8EAF1);
  static const inputBackground = Color(0xFFF7F7FA);
  static const inputBorder = Color(0xFFE8EAF1);
  static const radiusInput = 14.0;
  static const radiusButton = 14.0;
  static const radiusCard = 22.0;
  static const buttonHeight = 52.0;
  static const iconSmall = 18.0;
  static const iconMedium = 22.0;
  static const iconLarge = 28.0;
  static const ink = Color(0xFF1D2433);
  static const muted = Color(0xFF7A8499);
  static const primary = Color(0xFF000000);
  static const primaryContainer = Color(0xFF202124);
  static const secondary = Color(0xFF1D2433);
  static const socialGoogle = Color(0xFF4285F4);
  static const socialApple = Color(0xFF1D1B2A);
  static const accent = Color(0xFF00D1FF);
  static const error = Color(0xFF9B1C1C);
  static const errorSurface = Color(0xFFFFE5E5);
  /// Verde usado para marcadores de mapa e confirmações positives.
  static const positive = Color(0xFF1DB954);
  /// Antes verde; agora amarelo Mercado Livre (#FFE600).
  static const success = Color(0xFFFFE600);
  /// Fundo suave para uso com [success] (ex.: círculo de status).
  static const successContainer = Color(0xFFFFF6B3);
  static const warning = Color(0xFFF6A800);
}
