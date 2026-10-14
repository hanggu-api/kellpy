import 'package:flutter_test/flutter_test.dart';

import 'package:flowai/data/vehicle_catalog.dart';

void main() {
  test('marca filtra modelos e não mistura carro/moto', () {
    expect(VehicleCatalog.brandsForType('moto'), contains('Honda'));
    expect(VehicleCatalog.brandsForType('carro'), contains('Chevrolet'));
    final moto = VehicleCatalog.modelsForBrand('Honda', type: 'moto');
    expect(moto, contains('CG 160 Fan'));
    expect(moto, isNot(contains('Civic')));
    final carro = VehicleCatalog.modelsForBrand('Honda', type: 'carro');
    expect(carro, contains('Civic'));
    expect(carro, isNot(contains('CG 160 Fan')));
  });

  test('cores têm nome + amostra, incluindo verde/amarelo/marrom', () {
    final names = VehicleCatalog.colorNames;
    for (final expected in ['Preto', 'Verde', 'Amarelo', 'Marrom']) {
      expect(names, contains(expected));
    }
    expect(VehicleCatalog.colorOf('Verde'), isNotNull);
    expect(VehicleCatalog.colorOf('Roxo Neon'), isNull);
  });

  test('anos cobrem pelo menos 15 anos', () {
    final years = VehicleCatalog.years();
    final current = DateTime.now().year;
    expect(years.length, greaterThanOrEqualTo(17));
    expect(years.first, '${current + 1}');
    expect(years, contains('${current - 15}'));
  });
}
