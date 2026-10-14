import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/widgets/food_place_page.dart';
import 'package:flowai/widgets/fuel_place_page.dart';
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
}
