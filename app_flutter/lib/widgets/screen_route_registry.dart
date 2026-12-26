class ScreenRouteDefinition {
  const ScreenRouteDefinition({
    required this.path,
    required this.screenKey,
    this.handledInScreen = false,
  });

  final String path;
  final String? screenKey;
  final bool handledInScreen;
}

const screenRouteDefinitions = [
  ScreenRouteDefinition(path: '/', screenKey: 'public_home'),
  ScreenRouteDefinition(
    path: '/ride-share/:token',
    screenKey: 'public_ride_tracking',
  ),
  ScreenRouteDefinition(
    path: '/login',
    screenKey: 'login',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(path: '/cart', screenKey: 'store_cart'),
  ScreenRouteDefinition(
    path: '/register',
    screenKey: 'register',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/home',
    screenKey: 'client_home',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/profile',
    screenKey: 'client_profile',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(path: '/client/explore', screenKey: 'client_explore'),
  ScreenRouteDefinition(
    path: '/client/favorites',
    screenKey: 'client_favorites',
  ),
  ScreenRouteDefinition(
    path: '/client/trusted-contacts',
    screenKey: 'client_trusted_contacts',
  ),
  ScreenRouteDefinition(
    path: '/client/history',
    screenKey: 'client_history',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/store-orders',
    screenKey: 'client_store_orders',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/dining-order-confirmation',
    screenKey: 'client_dining_order_confirmation',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/dining-scan',
    screenKey: 'client_dining_scan',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/store-staff',
    screenKey: 'client_store_staff',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/waiter/:storeId',
    screenKey: 'client_waiter_tables',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/verification',
    screenKey: 'client_verification',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(path: '/client/ride/:id', screenKey: null),
  ScreenRouteDefinition(
    path: '/client/card-payment/:id',
    screenKey: 'client_card_payment',
  ),
  ScreenRouteDefinition(
    path: '/client/mercadopago-card',
    screenKey: 'client_payment_methods',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/ride-details/:id',
    screenKey: 'client_ride_details',
  ),
  ScreenRouteDefinition(path: '/client/ride-radar/:id', screenKey: null),
  ScreenRouteDefinition(
    path: '/client/food',
    screenKey: 'client_food',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/food-feed/:placeId',
    screenKey: 'client_food',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/pharmacies',
    screenKey: 'client_pharmacies',
  ),
  ScreenRouteDefinition(path: '/client/beauty', screenKey: 'client_beauty'),
  ScreenRouteDefinition(
    path: '/client/beauty/booking',
    screenKey: 'client_beauty_booking',
  ),
  ScreenRouteDefinition(
    path: '/client/beauty/:slug',
    screenKey: 'client_beauty_store',
  ),
  ScreenRouteDefinition(path: '/loja', screenKey: 'store_public_home'),
  ScreenRouteDefinition(
    path: '/client/rating/:id',
    screenKey: 'client_rating',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/notifications',
    screenKey: 'client_notifications',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/client/ride-chat/:id',
    screenKey: 'client_ride_chat',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/store-owner/home',
    screenKey: 'store_owner_home',
  ),
  ScreenRouteDefinition(
    path: '/store-owner/stores/:storeId/dining',
    screenKey: 'provider_store_dining',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/delivery-driver/home',
    screenKey: 'delivery_driver_home',
  ),
  ScreenRouteDefinition(
    path: '/delivery-driver/profile',
    screenKey: 'delivery_driver_profile',
  ),
  ScreenRouteDefinition(
    path: '/provider/home',
    screenKey: 'provider_home',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/provider/notifications',
    screenKey: 'provider_notifications',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/provider/ride-chat/:id',
    screenKey: 'provider_ride_chat',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/provider/rating/:id',
    screenKey: 'provider_rating',
  ),
  ScreenRouteDefinition(
    path: '/provider/wallet',
    screenKey: 'provider_wallet',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/provider/activity',
    screenKey: 'provider_activity',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/provider/settings',
    screenKey: 'provider_settings',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/provider/storefront',
    screenKey: 'provider_storefront',
  ),
  ScreenRouteDefinition(
    path: '/provider/stores/:storeId/dining',
    screenKey: 'provider_store_dining',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/provider/verification',
    screenKey: 'provider_verification',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(path: '/provider/connect-onboarding', screenKey: null),
  ScreenRouteDefinition(
    path: '/provider/profile',
    screenKey: 'provider_profile',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/provider/point',
    screenKey: 'provider_point',
    handledInScreen: true,
  ),
  ScreenRouteDefinition(
    path: '/provider/point-charge',
    screenKey: 'provider_point_charge',
  ),
  ScreenRouteDefinition(path: '/loja/:slug', screenKey: 'storefront'),
  ScreenRouteDefinition(path: '/:slug', screenKey: 'storefront'),
];

ScreenRouteDefinition? screenRouteForPath(String path) {
  final normalizedPath = Uri.tryParse(path)?.path;
  if (normalizedPath == null) return null;

  for (final route in screenRouteDefinitions) {
    if (_matchesRoute(route.path, normalizedPath)) return route;
  }
  return null;
}

String? screenKeyForPath(String path) => screenRouteForPath(path)?.screenKey;

bool _matchesRoute(String pattern, String path) {
  final patternSegments = pattern.split('/').where((part) => part.isNotEmpty);
  final pathSegments = path.split('/').where((part) => part.isNotEmpty);
  final expected = patternSegments.toList();
  final actual = pathSegments.toList();
  if (expected.length != actual.length) return false;
  for (var index = 0; index < expected.length; index++) {
    if (!expected[index].startsWith(':') && expected[index] != actual[index]) {
      return false;
    }
  }
  return true;
}
