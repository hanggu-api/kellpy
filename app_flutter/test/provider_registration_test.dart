import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/provider_registration.dart';

void main() {
  test('includes Stripe required identity names in driver registration', () {
    final profile = buildProviderConnectProfile(
      fullName: 'Mariana Alves Silva',
      cpf: '52998224725',
      addressLine1: 'Rua das Flores',
      addressNumber: '123',
      addressComplement: '',
      city: 'Imperatriz',
      state: 'MA',
      postalCode: '65900000',
      consent: true,
    );

    expect(profile['givenName'], 'Mariana');
    expect(profile['surname'], 'Alves Silva');
    expect(profile['cpf'], '52998224725');
    expect(profile['address'], {
      'line1': 'Rua das Flores',
      'number': '123',
      'complement': '',
      'city': 'Imperatriz',
      'state': 'MA',
      'postalCode': '65900000',
    });
    expect(profile['consent'], isTrue);
  });
}
