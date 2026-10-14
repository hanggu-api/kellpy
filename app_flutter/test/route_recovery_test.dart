import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/services/route_recovery.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('migrates a saved legacy card route to ride details', () async {
    const legacyRoute = '/client/card-payment/service-123';
    const migratedRoute = '/client/ride-details/service-123';

    await RouteRecoveryStorage.clear();
    await RouteRecoveryStorage.save(legacyRoute);

    expect(await RouteRecoveryStorage.read(), migratedRoute);
    expect(await RouteRecoveryStorage.read(), migratedRoute);

    await RouteRecoveryStorage.clear();
    expect(await RouteRecoveryStorage.read(), isNull);
  });

  test(
    'preserves query parameters when migrating a saved card route',
    () async {
      await RouteRecoveryStorage.clear();
      await RouteRecoveryStorage.save(
        '/client/card-payment/service-123?source=notification',
      );

      expect(
        await RouteRecoveryStorage.read(),
        '/client/ride-details/service-123?source=notification',
      );
    },
  );

  testWidgets('restores a legacy card route without redirecting in a loop', (
    tester,
  ) async {
    const rideDetailsRoute = '/client/ride-details/service-123';
    await RouteRecoveryStorage.clear();
    await RouteRecoveryStorage.save('/client/card-payment/service-123');

    final router = GoRouter(
      initialLocation: '/client/card-payment/service-123',
      redirect: (_, state) async {
        final pendingRoute = await RouteRecoveryStorage.read();
        if (pendingRoute != null && state.uri.toString() != pendingRoute) {
          return pendingRoute;
        }
        return null;
      },
      routes: [
        GoRoute(
          path: '/client/card-payment/:id',
          redirect: (_, state) =>
              '/client/ride-details/${state.pathParameters['id']}',
        ),
        GoRoute(
          path: '/client/ride-details/:id',
          builder: (_, state) =>
              Material(child: Text(state.pathParameters['id']!)),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, rideDetailsRoute);
    expect(find.text('service-123'), findsOneWidget);
  });
}
