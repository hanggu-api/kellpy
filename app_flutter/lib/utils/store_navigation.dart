import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../models/store.dart';
import '../services/app_route_link_service.dart';

Future<void> navigateToStoreDestination(
  BuildContext context,
  StoreData store, {
  String? rideCategory,
}) async {
  final latitude = store.location.lat;
  final longitude = store.location.lng;
  if (latitude == null ||
      longitude == null ||
      !latitude.isFinite ||
      !longitude.isFinite ||
      latitude.abs() > 90 ||
      longitude.abs() > 180) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Este estabelecimento não tem endereço para a rota.'),
      ),
    );
    return;
  }

  final address =
      [
            store.name,
            store.location.address,
            store.location.neighborhood,
            store.location.city,
            store.location.state,
          ]
          .whereType<String>()
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty)
          .toSet()
          .join(', ');
  final queryParameters = <String, String>{
    'rideLat': '$latitude',
    'rideLng': '$longitude',
    'rideAddress': address.isEmpty ? store.name : address,
    if (rideCategory == 'carro' || rideCategory == 'moto')
      'rideRequest': rideCategory!,
  };
  final resolved = await resolveAppRouteLink(
    context,
    rideCategory == 'moto' ? 'client.request_moto' : 'client.request_car',
    queryParameters: queryParameters,
  );
  if (context.mounted) context.go(resolved);
}
