import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../constants/api_config.dart';

enum DriverOfferAction { accept, decline }

class DriverOfferActionException implements Exception {
  const DriverOfferActionException(this.message);

  final String message;

  @override
  String toString() => message;
}

class DriverOfferNotificationData {
  const DriverOfferNotificationData({
    required this.offerId,
    required this.serviceId,
    required this.title,
    required this.amount,
    required this.distanceToPickupKm,
    required this.distanceTotalKm,
    required this.originAddress,
    required this.destination,
    required this.description,
  });

  final String offerId;
  final String serviceId;
  final String title;
  final double? amount;
  final double? distanceToPickupKm;
  final double? distanceTotalKm;
  final String originAddress;
  final String destination;
  final String description;

  String get amountLabel => amount == null
      ? 'Valor indisponível'
      : NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$ ').format(amount);

  String get body => [
    'Até embarque: ${_distanceLabel(distanceToPickupKm)} · '
        'Viagem: ${_distanceLabel(distanceTotalKm)}',
    'Origem: $originAddress',
    'Destino: $destination',
    if (description.isNotEmpty) description,
  ].join('\n');

  String get notificationTitle =>
      amount == null ? title : '$title · $amountLabel';

  String get payload => jsonEncode({
    'type': 'DISPATCH',
    'offerId': offerId,
    'serviceId': serviceId,
  });

  static DriverOfferNotificationData? tryParse(Map<String, dynamic> data) {
    if (data['type']?.toString() != 'DISPATCH') return null;
    final offerId = data['offerId']?.toString().trim() ?? '';
    final serviceId = data['serviceId']?.toString().trim() ?? '';
    if (offerId.isEmpty || serviceId.isEmpty) return null;

    return DriverOfferNotificationData(
      offerId: offerId,
      serviceId: serviceId,
      title: data['title']?.toString().trim().isNotEmpty == true
          ? data['title'].toString()
          : 'Nova corrida disponível',
      amount: _number(data['amount']),
      distanceToPickupKm: _number(data['distanceToPickupKm']),
      distanceTotalKm: _number(data['distanceTotalKm']),
      originAddress: _address(data['originAddress'], 'Embarque não informado'),
      destination: _address(data['destination'], 'Destino não informado'),
      description: data['description']?.toString().trim() ?? '',
    );
  }

  static double? _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  static String _address(Object? value, String fallback) {
    final address = value?.toString().trim();
    return address == null || address.isEmpty ? fallback : address;
  }

  static String _distanceLabel(double? distance) => distance == null
      ? 'não informada'
      : '${NumberFormat('0.0', 'pt_BR').format(distance)} km';
}

Future<void> respondToDriverOffer({
  required String offerId,
  required DriverOfferAction actionId,
  required String token,
  http.Client? client,
}) async {
  if (token.trim().isEmpty) {
    throw const DriverOfferActionException(
      'Sessão ausente. Abra o app para entrar e responder.',
    );
  }

  final actionPath = switch (actionId) {
    DriverOfferAction.accept => 'accept-provider',
    DriverOfferAction.decline => 'decline',
  };
  final uri = Uri.parse(
    '${ApiConfig.baseUrl}/services/offers/${Uri.encodeComponent(offerId)}/$actionPath',
  );
  final requestClient = client ?? http.Client();
  try {
    final response = await requestClient
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: '{}',
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'A oferta não está mais disponível.';
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['error'] is String) {
          message = decoded['error'] as String;
        }
      } on FormatException {
        // Keep the explicit, safe message for non-JSON error responses.
      }
      throw DriverOfferActionException(message);
    }
  } finally {
    if (client == null) requestClient.close();
  }
}
