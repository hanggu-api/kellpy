import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/place_category_translation.dart';

void main() {
  test('translates Google Places and OSM categories into Portuguese', () {
    expect(translatePlaceCategory('Nail salon'), 'Beleza e estética');
    expect(translatePlaceCategory('Beauty'), 'Beleza e estética');
    expect(translatePlaceCategory('grocery_or_supermarket'), 'Supermercado');
    expect(
      translatePlaceCategory('Fast Food'),
      'Restaurante de comida rápida',
    );
    expect(
      translatePlaceCategory('Loja de moda feminina'),
      'Loja de moda feminina',
    );
  });

  test('uses the generic Portuguese label for unknown categories', () {
    expect(translatePlaceCategory('some unknown category'), 'Estabelecimento');
    expect(translatePlaceCategory('generic'), 'Estabelecimento');
    expect(translatePlaceCategory(''), 'Estabelecimento');
  });
}
