import 'package:flutter/material.dart';

import '../../providers/location_provider.dart';
import '../../services/dish_illustration_service.dart';
import 'client_store_ordering_screen.dart';

class ClientFoodOrderingScreen extends StatelessWidget {
  const ClientFoodOrderingScreen({
    super.key,
    this.locationProvider,
    this.illustrationService,
  });

  final LocationProvider? locationProvider;
  final DishIllustrationService? illustrationService;

  @override
  Widget build(BuildContext context) => ClientStoreOrderingScreen(
    storeType: 'food',
    copy: ClientStoreOrderingCopy.food,
    locationProvider: locationProvider,
    illustrationService: illustrationService,
  );
}
