import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/fresh_buyer_storefront_widgets.dart';
import 'package:flowai/widgets/food_place_page.dart';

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

MockClient _mockPopulatedFoodClient() => MockClient((request) async {
  if (request.url.path.endsWith('/profile')) {
    return http.Response(
      jsonEncode({
        'name': 'Restaurante de Teste',
        'address': 'Rua de Teste, 10',
        'category': 'Lanchonete',
        'rating': 4.8,
        'userRatingsTotal': 36,
        'editorial': 'Lanches preparados na hora.',
        'openNow': true,
        'social': {'whatsapp': '5599999999999'},
      }),
      200,
    );
  }
  if (request.url.path.endsWith('/menu')) {
    return http.Response(
      jsonEncode({
        'itemCount': 2,
        'categories': [
          {
            'name': 'Lanches',
            'items': [
              {
                'name': 'X-tudo',
                'description': 'Pão, carne e queijo',
                'price': 'R\$ 25,00',
              },
            ],
          },
          {
            'name': 'Bebidas',
            'items': [
              {
                'name': 'Suco natural',
                'description': 'Laranja feita na hora',
                'price': 'R\$ 8,00',
              },
            ],
          },
        ],
      }),
      200,
    );
  }
  return http.Response('{}', 404);
});

void main() {
  const prediction = PlacePrediction(
    placeId: 'catalog:place:food-test',
    description: 'Rua de Teste, 10',
    mainText: 'Restaurante de Teste',
    distanceMeters: 2400,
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
        FreshBuyerStorefrontTheme.surface,
      );
      expect(find.byType(FreshBuyerEmptyState), findsOneWidget);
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

      expect(find.text('Não foi possível carregar o catálogo'), findsOneWidget);
      expect(find.text('Cardápio ainda não disponível'), findsNothing);
    }, () => _mockClient(menuStatus: 503));
  });

  testWidgets('shows food storefront details and filters menu categories', (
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

      expect(find.text('Restaurante de Teste'), findsNWidgets(2));
      expect(find.text('Lanchonete'), findsOneWidget);
      expect(find.text('Lanches'), findsWidgets);
      expect(find.text('X-tudo'), findsOneWidget);
      expect(find.text('Suco natural'), findsOneWidget);
      expect(find.text('Buscar no cardápio'), findsOneWidget);
      expect(find.text('2,4 km'), findsOneWidget);
      expect(find.text('~7 min'), findsOneWidget);
      expect(find.byIcon(Icons.place_outlined), findsOneWidget);
      expect(find.byIcon(Icons.access_time_rounded), findsOneWidget);
      expect(find.textContaining('linha reta'), findsNothing);
      expect(
        tester.widget<Text>(find.text('Aberto agora')).style?.color,
        FreshBuyerStorefrontTheme.positive,
      );
      final productGrid = tester.widget<SliverGrid>(find.byType(SliverGrid));
      expect(
        (productGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        2,
      );
      final drinksCategory = find.descendant(
        of: find.byType(FreshBuyerCategoryCarousel),
        matching: find.text('Bebidas'),
      );
      final categoryCard = find.byKey(const ValueKey('store-category-Bebidas'));
      await tester.ensureVisible(drinksCategory);
      await tester.tap(drinksCategory);
      await tester.pumpAndSettle();

      final selectedCategoryCard = tester.widget<AnimatedContainer>(
        find.descendant(
          of: categoryCard,
          matching: find.byType(AnimatedContainer),
        ),
      );
      final selectedCategoryDecoration =
          selectedCategoryCard.decoration! as BoxDecoration;
      expect(
        selectedCategoryDecoration.border!.top.color,
        AppAppearance.freshBuyerFood,
      );
      expect(selectedCategoryDecoration.color, AppAppearance.neutralSurface);
      expect(
        tester.widget<Text>(drinksCategory).style?.color,
        AppAppearance.freshBuyerFood,
      );
      expect(find.text('Suco natural'), findsOneWidget);
      expect(find.text('X-tudo'), findsNothing);
    }, _mockPopulatedFoodClient);
  });

  testWidgets('search opens at the top and shows matching items in a card', (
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

      final storefrontSearch = find.byType(TextField);
      await tester.ensureVisible(storefrontSearch);
      await tester.tap(storefrontSearch);
      await tester.pumpAndSettle();

      final search = find.byType(TextField);
      expect(tester.getTopLeft(search).dy, lessThan(120));
      expect(find.byType(Card), findsOneWidget);

      await tester.enterText(search, 'x-tudo');
      await tester.pumpAndSettle();

      expect(find.text('X-tudo'), findsOneWidget);
      expect(find.text('Suco natural'), findsNothing);
      await tester.tap(find.byTooltip('Fechar busca'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }, _mockPopulatedFoodClient);
  });
}
