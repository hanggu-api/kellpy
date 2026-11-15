import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/brazilian_vehicle_plate.dart';

void main() {
  test('accepts and normalizes Mercosul plates', () {
    expect(isValidBrazilianVehiclePlate('abc1d23'), isTrue);
    expect(normalizeBrazilianVehiclePlate(' abc1d23 '), 'ABC1D23');
  });

  test('accepts the previous Brazilian plate format', () {
    expect(isValidBrazilianVehiclePlate('abc-1234'), isTrue);
    expect(normalizeBrazilianVehiclePlate('abc1234'), 'ABC-1234');
  });

  test('rejects incomplete or malformed plates', () {
    expect(isValidBrazilianVehiclePlate('ABC12D3'), isFalse);
    expect(isValidBrazilianVehiclePlate('1234567'), isFalse);
    expect(isValidBrazilianVehiclePlate(''), isFalse);
  });

  test(
    'explains why the registration plate shown in the report is invalid',
    () {
      expect(
        brazilianVehiclePlateFormatError('ADE276E3'),
        'Formato inválido. Use ABC1D23 (Mercosul) ou ABC-1234 (antigo).',
      );
      expect(brazilianVehiclePlateFormatError('ADE2G63'), isNull);
      expect(brazilianVehiclePlateFormatError('ADE-2763'), isNull);
      expect(brazilianVehiclePlateFormatError(''), isNull);
    },
  );
}
