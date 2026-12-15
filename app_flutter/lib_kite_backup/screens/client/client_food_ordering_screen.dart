import 'package:flutter/material.dart';

import '../../providers/location_provider.dart';
import '../../services/dish_illustration_service.dart';
import '../../services/store_service.dart';
import 'client_food_social_feed_screen.dart';

class ClientFoodOrderingScreen extends StatelessWidget {
  const ClientFoodOrderingScreen({
    super.key,
    this.locationProvider,
    this.illustrationService,
    this.storeService,
  });

  final LocationProvider? locationProvider;
  final DishIllustrationService? illustrationService;
  final StoreService? storeService;

  @override
  Widget build(BuildContext context) => ClientFoodSocialFeedScreen(
    locationProvider: locationProvider,
    illustrationService: illustrationService,
    storeService: storeService,
  );
}
