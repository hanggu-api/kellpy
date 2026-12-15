import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/app_appearance_service.dart';
import 'package:flowai/theme/app_appearance.dart';

void main() {
  const jsonConfig = {
    'audience': 'CLIENT',
    'version': 3,
    'updatedAt': '2026-10-28T00:00:00.000Z',
    'primary': '#000000',
    'background': '#F5F5F5',
    'surface': '#FFFFFF',
    'text': '#111111',
    'muted': '#6B6B6B',
    'border': '#E2E2E2',
    'buttonRadius': 8,
    'cardRadius': 16,
    'inputRadius': 10,
    'buttonHeight': 60,
  };

  test('uses the approved brand and surface colors by default', () {
    final client = AppAppearanceConfig.defaults('CLIENT');
    final provider = AppAppearanceConfig.defaults('PROVIDER');
    final theme = AppAppearance.buildTheme(appearance: client);

    expect(client.primary, const Color(0xFF4B67CA));
    expect(AppAppearance.appRed, const Color(0xFFFF3D65));
    expect(client.background, const Color(0xFFFFFFFF));
    expect(client.surface, const Color(0xFFFFFFFF));
    expect(client.border, const Color(0xFFFFFFFF));
    expect(theme.colorScheme.primary, const Color(0xFF4B67CA));
    expect(provider.primary, const Color(0xFF4B67CA));
    expect(provider.background, const Color(0xFFFFFFFF));
    expect(provider.surface, const Color(0xFFFFFFFF));
    expect(provider.muted, const Color(0xFF6B6B6B));
    expect(provider.border, const Color(0xFFFFFFFF));
    final providerTheme = AppAppearance.buildTheme(appearance: provider);
    expect(providerTheme.colorScheme.primary, AppAppearance.providerPrimary);
    expect(
      providerTheme.colorScheme.primaryContainer,
      AppAppearance.providerBackground,
    );
    expect(
      AppAppearance.buildTheme(appearance: provider).cardTheme.elevation,
      1.5,
    );
    expect(theme.cardTheme.elevation, 0);
  });

  test('parses published settings and applies them to the shared theme', () {
    final config = AppAppearanceConfig.fromJson(jsonConfig);
    final theme = AppAppearance.buildTheme(appearance: config);

    expect(config.toJson()['primary'], '#000000');
    expect(theme.colorScheme.primary, const Color(0xFF000000));
    expect(theme.scaffoldBackgroundColor, const Color(0xFFF5F5F5));
    expect(theme.cardTheme.shape, isA<RoundedRectangleBorder>());
    expect(
      (theme.cardTheme.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(16),
    );
    expect(
      theme.filledButtonTheme.style!.minimumSize!.resolve({}),
      const Size.fromHeight(60),
    );
  });

  test(
    'keeps the configured driver appearance inside provider theme scope',
    () {
      final config = AppAppearanceConfig.fromJson({
        ...jsonConfig,
        'audience': 'PROVIDER',
        'primary': '#292929',
      });
      final theme = AppAppearance.applyDriverTheme(
        AppAppearance.buildTheme(appearance: config),
      );

      expect(theme.colorScheme.primary, AppAppearance.providerPrimary);
      expect(theme.scaffoldBackgroundColor, AppAppearance.providerBackground);
      expect(theme.colorScheme.primaryContainer, AppAppearance.surface);
      expect(theme.navigationBarTheme.indicatorColor, Colors.transparent);
      expect(
        theme.extension<AppAppearanceTokens>()?.appearance.audience,
        'PROVIDER',
      );
    },
  );

  test(
    'loads published appearance through the public Worker endpoint',
    () async {
      final client = MockClient((request) async {
        expect(request.url.path, endsWith('/layout/appearance'));
        expect(request.url.queryParameters['audience'], 'CLIENT');
        return http.Response(jsonEncode(jsonConfig), 200);
      });
      final service = AppAppearanceService(client: client);
      addTearDown(service.close);

      final config = await service.load('CLIENT');

      expect(config.buttonHeight, 60);
      expect(config.background, const Color(0xFFF5F5F5));
    },
  );

  test(
    'rejects invalid published colors instead of silently accepting them',
    () {
      expect(
        () => AppAppearanceConfig.fromJson({...jsonConfig, 'primary': 'blue'}),
        throwsFormatException,
      );
    },
  );
}
