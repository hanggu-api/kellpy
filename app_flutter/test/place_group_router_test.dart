import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/widgets/food_place_page.dart';
import 'package:flowai/widgets/fuel_place_page.dart';
import 'package:flowai/widgets/fresh_buyer_place_storefront_page.dart';
import 'package:flowai/widgets/group_place_page.dart';
import 'package:flowai/widgets/hotel_place_page.dart';
import 'package:flowai/widgets/pharmacy_place_page.dart';
import 'package:flowai/widgets/place_page.dart';
import 'package:flowai/widgets/place_router.dart';

PlacePrediction _pred(PlaceGroup group) => PlacePrediction(
  placeId: 'test-${group.name}',
  description: 'Descricao ${group.name}',
  mainText: 'Nome ${group.name}',
  types: const ['restaurant'],
  group: group,
  meta: const {'lat': -5.53, 'lng': -47.47},
);

void main() {
  test('roteador abre pagina certa por grupo (Parte 2)', () {
    final food = placeGroupRoute(prediction: _pred(PlaceGroup.food));
    final pharmacy = placeGroupRoute(prediction: _pred(PlaceGroup.pharmacy));
    final fuel = placeGroupRoute(prediction: _pred(PlaceGroup.fuel));
    final hotel = placeGroupRoute(prediction: _pred(PlaceGroup.hotel));
    final generic = placeGroupRoute(prediction: _pred(PlaceGroup.generic));

    final routes = {
      PlaceGroup.food: food,
      PlaceGroup.pharmacy: pharmacy,
      PlaceGroup.fuel: fuel,
      PlaceGroup.hotel: hotel,
      PlaceGroup.generic: generic,
    };
    for (final entry in routes.entries) {
      final route = entry.value;
      expect(route, isNotNull);
      expect(route.settings.name, '/places/${entry.key.name}');
    }
  });

  test('paginas por grupo aceitam o mesmo PlacePrediction', () {
    expect(
      () => FoodPlacePage(prediction: _pred(PlaceGroup.food)),
      returnsNormally,
    );
    expect(
      () => PharmacyPlacePage(prediction: _pred(PlaceGroup.pharmacy)),
      returnsNormally,
    );
    expect(
      () => FuelPlacePage(prediction: _pred(PlaceGroup.fuel)),
      returnsNormally,
    );
    expect(
      () => HotelPlacePage(prediction: _pred(PlaceGroup.hotel)),
      returnsNormally,
    );
    expect(
      () => PlacePage(prediction: _pred(PlaceGroup.generic)),
      returnsNormally,
    );
  });

  testWidgets('exibe a vitrine Fresh Buyer para todas as categorias', (
    tester,
  ) async {
    final emptyTitles = {
      PlaceGroup.food: 'Cardápio ainda não disponível',
      PlaceGroup.pharmacy: 'Produtos ainda não disponíveis',
      PlaceGroup.fuel: 'Combustíveis e serviços ainda não disponíveis',
      PlaceGroup.hotel: 'Hospedagem e serviços ainda não disponíveis',
      PlaceGroup.generic: 'Produtos e serviços ainda não disponíveis',
    };

    await http.runWithClient(
      () async {
        for (final group in PlaceGroup.values) {
          await tester.pumpWidget(
            MaterialApp(
              home: GroupPlacePage(
                prediction: _pred(group),
                group: group,
                tokenProvider: () => 'test-token',
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(FreshBuyerPlaceStorefrontPage), findsOneWidget);
          expect(find.text(emptyTitles[group]!), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/profile')) {
          return http.Response(
            jsonEncode({
              'name': 'Loja de teste',
              'address': 'Rua de Teste, 10',
              'category': 'Loja',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/menu')) {
          return http.Response(
            jsonEncode({'placeKey': 'test-store', 'categories': []}),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
  });

  testWidgets('direciona lojas genéricas para a página de grupo unificada', (
    tester,
  ) async {
    final route = placeGroupRoute(prediction: _pred(PlaceGroup.generic));
    late Widget routedPage;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            routedPage = (route as MaterialPageRoute<void>).builder(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(routedPage, isA<GroupPlacePage>());
  });
}
