import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/ride_offer_voice_scripts.dart';

void main() {
  group('RideOfferVoiceScripts', () {
    test('calculates the offered amount per trip kilometer', () {
      expect(
        RideOfferVoiceScripts.pricePerKm(offerAmount: 42, tripDistanceKm: 8),
        5.25,
      );
    });

    test('does not calculate price per kilometer without valid distance', () {
      for (final distance in [null, 0.0, -1.0, double.infinity]) {
        expect(
          RideOfferVoiceScripts.pricePerKm(
            offerAmount: 42,
            tripDistanceKm: distance,
          ),
          isNull,
        );
      }
    });

    test(
      'announces fare, trip metric, pickup, destination, and accept command',
      () {
        final announcement = RideOfferVoiceScripts.announcement(
          offerAmount: 42,
          farePerKm: 5.25,
          tripDistanceKm: 8,
          pickupAddress: 'Rua das Flores, Centro',
          destinationAddress: 'Avenida Brasil, Jardim América',
        );

        expect(announcement, contains('Valor da corrida: 42 reais.'));
        expect(
          announcement,
          contains('5 reais e 25 centavos por quilômetro da viagem.'),
        );
        expect(announcement, contains('Distância da viagem: 8,0 quilômetros.'));
        expect(announcement, contains('Embarque: Rua das Flores, Centro.'));
        expect(
          announcement,
          contains('Destino: Avenida Brasil, Jardim América.'),
        );
        expect(announcement, contains('diga “aceitar”.'));
      },
    );

    test('uses clear fallbacks when distance or addresses are missing', () {
      final announcement = RideOfferVoiceScripts.announcement(
        offerAmount: 0,
        farePerKm: null,
        tripDistanceKm: null,
        pickupAddress: '',
        destinationAddress: '',
      );

      expect(announcement, contains('Valor da corrida indisponível.'));
      expect(
        announcement,
        contains('Valor por quilômetro da viagem indisponível.'),
      );
      expect(announcement, contains('Embarque: endereço não informado.'));
      expect(announcement, contains('Destino: endereço não informado.'));
    });

    test('accepts only an explicit accept command', () {
      expect(RideOfferVoiceScripts.isAcceptCommand('aceitar'), isTrue);
      expect(RideOfferVoiceScripts.isAcceptCommand('ACEITAR!'), isTrue);
      expect(RideOfferVoiceScripts.isAcceptCommand('aceitar corrida'), isTrue);
      expect(RideOfferVoiceScripts.isAcceptCommand('não aceitar'), isFalse);
      expect(RideOfferVoiceScripts.isAcceptCommand('vou aceitar'), isFalse);
    });
  });
}
