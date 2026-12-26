import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/screen_route_registry.dart';

void main() {
  test('maps every visible app route to its SDUI screen key', () {
    final visibleRoutes = screenRouteDefinitions
        .where((route) => route.screenKey != null)
        .toList();

    expect(visibleRoutes, hasLength(49));
    for (final route in visibleRoutes) {
      final path = route.path.replaceAll(RegExp(r':\w+'), 'sample');
      expect(screenKeyForPath(path), route.screenKey, reason: route.path);
    }
  });

  test('covers every GoRoute path in the application router', () {
    final routerSource = File('lib/main.dart').readAsStringSync();

    for (final route in screenRouteDefinitions) {
      expect(
        routerSource,
        contains("path: '${route.path}'"),
        reason: route.path,
      );
    }

    expect(
      routerSource,
      contains(
        "path: '/client/food',\n"
        '      builder: (context, state) => const ClientFoodOrderingScreen(),',
      ),
    );
  });

  test('keeps redirect-only routes out of the screen renderer', () {
    expect(screenKeyForPath('/client/ride/ride-123'), isNull);
    expect(screenKeyForPath('/client/ride-radar/ride-123'), isNull);
    expect(screenKeyForPath('/provider/connect-onboarding'), isNull);
  });

  test('registers the passenger ride radar route as a native-only screen', () {
    expect(
      screenRouteForPath('/client/ride-radar/ride-123')?.screenKey,
      isNull,
    );
    expect(
      File('lib/main.dart').readAsStringSync(),
      contains("path: '/client/ride-radar/:id'"),
    );
    expect(
      File('lib/main.dart').readAsStringSync(),
      contains("path: '/client/store-delivery-radar/:id'"),
    );
  });

  test(
    'uses the screen-owned SDUI for routes already integrated in Flutter',
    () {
      expect(screenRouteForPath('/client/home')?.screenKey, 'client_home');
      expect(screenRouteForPath('/client/home')?.handledInScreen, isTrue);
      expect(
        screenRouteForPath('/client/store-orders')?.handledInScreen,
        isTrue,
      );
      expect(
        screenRouteForPath('/client/dining-scan')?.handledInScreen,
        isTrue,
      );
      expect(
        screenRouteForPath(
          '/client/dining-order-confirmation',
        )?.handledInScreen,
        isTrue,
      );
      expect(
        screenRouteForPath('/client/store-staff')?.handledInScreen,
        isTrue,
      );
      expect(
        screenRouteForPath('/client/waiter/store-123')?.handledInScreen,
        isTrue,
      );
      expect(
        screenRouteForPath(
          '/store-owner/stores/store-123/dining',
        )?.handledInScreen,
        isTrue,
      );
      expect(
        screenRouteForPath(
          '/provider/stores/store-123/dining',
        )?.handledInScreen,
        isTrue,
      );
      expect(screenRouteForPath('/client/food')?.handledInScreen, isTrue);
      expect(
        screenRouteForPath('/client/food-feed/place-123')?.handledInScreen,
        isTrue,
      );
      expect(screenRouteForPath('/provider/network'), isNull);
      expect(screenRouteForPath('/client/favorite-driver'), isNull);
      expect(
        screenRouteForPath('/delivery-driver/home')?.handledInScreen,
        isFalse,
      );
    },
  );
}
