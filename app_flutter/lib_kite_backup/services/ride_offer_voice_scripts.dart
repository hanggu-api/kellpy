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
    required double? farePerKm,
    required double? tripDistanceKm,
    required String pickupAddress,
    required String destinationAddress,
  }) {
    final parts = <String>[
      'Nova corrida.',
      if (offerAmount > 0 && offerAmount.isFinite)
        'Valor da corrida: ${_currency(offerAmount)}.'
      else
        'Valor da corrida indisponível.',
      if (farePerKm == null)
        'Valor por quilômetro da viagem indisponível.'
      else
        '${_currency(farePerKm)} por quilômetro da viagem.',
      if (tripDistanceKm != null && tripDistanceKm.isFinite)
        'Distância da viagem: '
            '${tripDistanceKm.toStringAsFixed(1).replaceAll('.', ',')} '
            'quilômetros.',
      'Embarque: ${_address(pickupAddress, fallback: 'endereço não informado')}.',
      'Destino: ${_address(destinationAddress, fallback: 'endereço não informado')}.',
      'Para aceitar esta corrida, diga “aceitar”.',
    ];
    return parts.join(' ');
  }

  static bool isAcceptCommand(String recognizedWords) => RegExp(
    r'^\s*aceitar(?:\s+corrida)?\s*[.!?]*\s*$',
    caseSensitive: false,
  ).hasMatch(recognizedWords);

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
