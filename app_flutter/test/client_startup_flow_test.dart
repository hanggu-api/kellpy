import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/client_startup_flow.dart';

void main() {
  test('prioritizes an active store order over an active ride', () {
    expect(
      clientStartupFlowRoute(hasActiveStoreOrder: true, activeRideId: 'ride-1'),
      '/client/store-orders',
    );
  });

  test('routes an active ride into the normal ride tracking flow', () {
    expect(
      clientStartupFlowRoute(
        hasActiveStoreOrder: false,
        activeRideId: 'ride/1',
      ),
      '/client/home?trackingRide=ride%2F1',
    );
  });

  test(
    'opens ride tracking directly without first showing the home screen',
    () {
      expect(
        clientStartupFlowRoute(
          hasActiveStoreOrder: false,
          activeRideId: 'ride-1',
        ),
        '/client/home?trackingRide=ride-1',
      );
    },
  );

  test('leaves normal route selection unchanged without an active flow', () {
    expect(clientStartupFlowRoute(hasActiveStoreOrder: false), isNull);
  });

  test('continues ride recovery when checking store orders fails', () async {
    Object? reportedError;
    final route = await resolveClientStartupFlow(
      hasActiveStoreOrder: () async => throw StateError('store API offline'),
      activeRideId: () async => 'ride-1',
      onError: (error, _) => reportedError = error,
    );

    expect(route, '/client/home?trackingRide=ride-1');
    expect(reportedError, isA<StateError>());
  });

  test(
    'falls back to normal navigation when active ride recovery fails',
    () async {
      final errors = <Object>[];
      final route = await resolveClientStartupFlow(
        hasActiveStoreOrder: () async => false,
        activeRideId: () async => throw StateError('ride API offline'),
        onError: (error, _) => errors.add(error),
      );

      expect(route, isNull);
      expect(errors, hasLength(1));
    },
  );
}
