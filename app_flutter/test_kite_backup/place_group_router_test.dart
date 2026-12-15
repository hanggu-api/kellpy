import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/screens/client/client_food_social_feed_screen.dart';
import 'package:flowai/utils/food_store_policy.dart';
import 'package:flowai/widgets/backend_storefront_page.dart';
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
  test('classifica negócios de comida preparada pelo tipo ou categoria', () {
    for (final type in [
      'restaurant',
      'fast_food',
      'bakery',
      'cafe',
      'pizzeria',
      'ice_cream',
      'food_court',
      'acai',
      'espetinho',
      'lanchonete',
      'padaria',
    ]) {
      expect(
        isFoodMenuStore(
          StoreData(
            id: 'store-$type',
            slug: 'store-$type',
            name: 'Estabelecimento',
            type: type,
            location: const StoreLocation(lat: null, lng: null, address: ''),
          ),
        ),
        isTrue,
        reason: '$type deve abrir o feed social',
      );
    }

    expect(
      isFoodMenuStore(
        StoreData(
          id: 'store-mixed',
          slug: 'store-mixed',
          name: 'Mercado com restaurante',
          type: 'generic',
          businessCategoryId: 'restaurant',
          location: const StoreLocation(lat: null, lng: null, address: ''),
        ),
      ),
      isTrue,
    );
    expect(
      isFoodMenuStore(
        StoreData(
          id: 'store-mixed-flag',
          slug: 'store-mixed-flag',
          name: 'Mercado com restaurante',
          type: 'generic',
          hasPreparedFoodMenu: true,
          location: const StoreLocation(lat: null, lng: null, address: ''),
        ),
      ),
      isTrue,
    );
    expect(
      isFoodMenuStore(
        StoreData(
          id: 'store-market',
          slug: 'store-market',
          name: 'Mercado',
          type: 'grocery',
          location: const StoreLocation(lat: null, lng: null, address: ''),
        ),
      ),
      isFalse,
    );
    expect(
      placeGroupFromJson('generic', types: const ['barber']),
      PlaceGroup.generic,
    );
    expect(
      placeGroupFromJson('generic', types: const ['fast_food']),
      PlaceGroup.food,
    );
  });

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

  testWidgets(
    'direciona restaurantes ao feed social e preserva outras vitrines',
    (tester) async {
      final foodRoute = placeGroupRoute(prediction: _pred(PlaceGroup.food));
      final genericRoute = placeGroupRoute(
        prediction: _pred(PlaceGroup.generic),
      );
      final pharmacyRoute = placeGroupRoute(
        prediction: _pred(PlaceGroup.pharmacy),
      );
      final mixedFoodRoute = placeGroupRoute(
        prediction: PlacePrediction(
          placeId: 'mixed-store',
          description: 'Loja mista',
          mainText: 'Loja mista',
          types: const ['generic'],
          group: PlaceGroup.generic,
          meta: const {
            'storeType': 'generic',
            'storeId': 'mixed-store',
            'storeSlug': 'mixed-store',
            'hasPreparedFoodMenu': true,
          },
        ),
      );
      late Widget foodPage;
      late Widget genericPage;
      late Widget pharmacyPage;
      late Widget mixedFoodPage;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              foodPage = (foodRoute as MaterialPageRoute<void>).builder(
                context,
              );
              genericPage = (genericRoute as MaterialPageRoute<void>).builder(
                context,
              );
              pharmacyPage = (pharmacyRoute as MaterialPageRoute<void>).builder(
                context,
              );
              mixedFoodPage = (mixedFoodRoute as MaterialPageRoute<void>)
                  .builder(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(foodPage, isA<ClientFoodSocialFeedScreen>());
      expect(genericPage, isA<BackendStorefrontPage>());
      expect(pharmacyPage, isA<BackendStorefrontPage>());
      expect(mixedFoodPage, isA<ClientFoodSocialFeedScreen>());
    },
  );
}
