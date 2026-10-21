import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/theme/brand_theme.dart';
import 'package:flowai/widgets/food_place_page.dart';
import 'package:flowai/widgets/place_detail_scaffold.dart';

String? _testToken() => 'test-token';

MockClient _mockClient({required int menuStatus}) =>
    MockClient((request) async {
      if (request.url.path.endsWith('/profile')) {
        return http.Response(
          jsonEncode({
            'name': 'Restaurante de Teste',
            'address': 'Rua de Teste, 10',
            'category': 'restaurant',
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/menu')) {
        return http.Response(
          jsonEncode({'placeKey': 'catalog:place:food-test', 'categories': []}),
          menuStatus,
        );
      }
      return http.Response('{}', 404);
    });

void main() {
  const prediction = PlacePrediction(
    placeId: 'catalog:place:food-test',
    description: 'Rua de Teste, 10',
    mainText: 'Restaurante de Teste',
    meta: {'lat': -5.509, 'lng': -47.456},
  );

  testWidgets('shows a clear empty state when the restaurant has no menu', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FoodPlacePage(
            prediction: prediction,
            tokenProvider: _testToken,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        BrandColors.background,
      );
      expect(find.byType(PlaceCatalogEmptyState), findsOneWidget);
      expect(find.text('Cardápio ainda não disponível'), findsOneWidget);
      expect(
        find.text(
          'Este estabelecimento ainda não cadastrou produtos para consulta pelo app.',
        ),
        findsOneWidget,
      );
    }, () => _mockClient(menuStatus: 200));
  });

  testWidgets('distinguishes a catalog load failure from an empty menu', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FoodPlacePage(
            prediction: prediction,
            tokenProvider: _testToken,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Não foi possível carregar o cardápio'), findsOneWidget);
      expect(find.text('Cardápio ainda não disponível'), findsNothing);
    }, () => _mockClient(menuStatus: 503));
  });
}
