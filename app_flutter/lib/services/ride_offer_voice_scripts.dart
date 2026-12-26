import 'driver_offer_notification.dart';

class RideOfferVoiceScripts {
  const RideOfferVoiceScripts._();

  static double? pricePerKm({
    required double offerAmount,
    required double? tripDistanceKm,
  }) {
    if (!offerAmount.isFinite ||
        offerAmount <= 0 ||
        tripDistanceKm == null ||
        !tripDistanceKm.isFinite ||
        tripDistanceKm <= 0) {
      return null;
    }
    return offerAmount / tripDistanceKm;
  }

  static String announcement({
    required double offerAmount,
    required double? distanceToPickupKm,
    required double? tripDistanceKm,
    required String pickupAddress,
  }) {
    final parts = <String>[
      'Nova corrida.',
      if (offerAmount > 0 && offerAmount.isFinite)
        'Valor da corrida: ${_currency(offerAmount)}.'
      else
        'Valor da corrida indisponível.',
      if (distanceToPickupKm == null || !distanceToPickupKm.isFinite)
        'Distância até o embarque não informada.'
      else
        'Distância até o embarque: '
            '${distanceToPickupKm.toStringAsFixed(1).replaceAll('.', ',')} '
            'quilômetros.',
      if (tripDistanceKm != null && tripDistanceKm.isFinite)
        'Distância da viagem: '
            '${tripDistanceKm.toStringAsFixed(1).replaceAll('.', ',')} '
            'quilômetros.',
      'Embarque: ${_address(pickupAddress, fallback: 'endereço não informado')}.',
      'Após o sinal, diga “aceitar” ou “recusar”.',
    ];
    return parts.join(' ');
  }

  static String deliveryAnnouncement({
    required double? fee,
    required double? distanceKm,
    required String pickupAddress,
  }) {
    final parts = <String>[
      'Nova entrega.',
      if (fee != null && fee.isFinite && fee > 0)
        'Valor da entrega: ${_currency(fee)}.'
      else
        'Valor da entrega indisponível.',
      if (distanceKm != null && distanceKm.isFinite)
        'Distância: ${distanceKm.toStringAsFixed(1).replaceAll('.', ',')} '
            'quilômetros.'
      else
        'Distância não informada.',
      'Retirada: ${_address(pickupAddress, fallback: 'endereço não informado')}.',
      'Após o sinal, diga “aceitar” ou “recusar”.',
    ];
    return parts.join(' ');
  }

  /// Anúncio quando a viagem está a ~200m do desembarque (destino).
  static String dropoffApproaching() {
    return 'Estamos chegando ao desembarque. '
        'Levante-se, pegue seus pertences. '
        'Abra a porta do carro. '
        'Após confirmar que é seguro.';
  }

  static DriverOfferAction? command(String recognizedWords) {
    final command = recognizedWords
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[.!?]+$'), '')
        .trim();
    if (RegExp(r'^aceitar(?:\s+corrida)?$').hasMatch(command)) {
      return DriverOfferAction.accept;
    }
    if (RegExp(
      r'^recusar(?:\s+(?:oferta|corrida|entrega))?$',
    ).hasMatch(command)) {
      return DriverOfferAction.decline;
    }
    return null;
  }

  static String _address(String value, {required String fallback}) {
    final address = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    return address.isEmpty ? fallback : address;
  }

  static String _currency(double value) {
    final cents = (value.abs() * 100).round();
    final reais = cents ~/ 100;
    final centavos = cents % 100;
    final sign = value < 0 ? 'menos ' : '';
    return '$sign$reais ${reais == 1 ? 'real' : 'reais'}'
        '${centavos == 0 ? '' : ' e $centavos '
                  '${centavos == 1 ? 'centavo' : 'centavos'}'}';
  }
}
