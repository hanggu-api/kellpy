import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/services/last_visited_route_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('accepts only safe pages belonging to the signed-in role', () {
    expect(
      LastVisitedRouteService.safeRouteForRole('/client/explore', 'CLIENT'),
      '/client/explore',
    );
    expect(
      LastVisitedRouteService.safeRouteForRole('/provider/profile', 'CLIENT'),
      isNull,
    );
    expect(
      LastVisitedRouteService.safeRouteForRole(
        '/client/home?rideAddress=private',
        'CLIENT',
      ),
      isNull,
    );
    expect(
      LastVisitedRouteService.safeRouteForRole(
        '/client/card-payment/ride-1',
        'CLIENT',
      ),
      isNull,
    );
    expect(
      LastVisitedRouteService.safeRouteForRole(
        '/client/ride-radar/ride-1',
        'CLIENT',
      ),
      isNull,
    );
    expect(
      LastVisitedRouteService.safeRouteForRole('/padaria-central', 'CLIENT'),
      '/padaria-central',
    );
    expect(
      LastVisitedRouteService.safeRouteForRole(
        '/delivery-driver/profile',
        'DELIVERY_DRIVER',
      ),
      '/delivery-driver/profile',
    );
    expect(
      LastVisitedRouteService.safeRouteForRole(
        '/store-owner/home',
        'STORE_OWNER',
      ),
      '/store-owner/home',
    );
    expect(
      LastVisitedRouteService.safeGuestRoute('/client/explore'),
      '/client/explore',
    );
    expect(LastVisitedRouteService.safeGuestRoute('/client/profile'), isNull);
  });

  test('reads a safe local route for the initial location', () async {
    SharedPreferences.setMockInitialValues({
      'last_visited_route_v1_client-1:CLIENT': '/client/food',
    });
    final service = LastVisitedRouteService(
      client: MockClient((_) async => http.Response('{}', 200)),
    );

    expect(
      await service.readInitialRoute(userId: 'client-1', role: 'CLIENT'),
      '/client/food',
    );
    expect(
      await service.readInitialRoute(userId: 'client-1', role: 'PROVIDER'),
      isNull,
    );
  });

  testWidgets('restores a saved route when no active operation exists', (
    tester,
  ) async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.headers['Authorization'], 'Bearer test-token');
      return http.Response(
        jsonEncode({'route': '/client/explore'}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final service = LastVisitedRouteService(client: client);
    await service.prepareForUser(
      userId: 'client-1',
      role: 'CLIENT',
      token: 'test-token',
    );
    final router = _router(service, hasActiveOperation: false);
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/client/explore',
    );
  });

  testWidgets('keeps the home page when an active operation has priority', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        return http.Response(
          jsonEncode({'route': '/client/explore'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 200);
    });
    final service = LastVisitedRouteService(client: client);
    await service.prepareForUser(
      userId: 'client-1',
      role: 'CLIENT',
      token: 'test-token',
    );
    final router = _router(service, hasActiveOperation: true);
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(router.routerDelegate.currentConfiguration.uri.path, '/client/home');
  });
}

GoRouter _router(
  LastVisitedRouteService service, {
  required bool hasActiveOperation,
}) => GoRouter(
  initialLocation: '/client/home',
  routes: [
    GoRoute(
      path: '/client/home',
      builder: (context, _) => _RestoreOnLoad(
        service: service,
        hasActiveOperation: hasActiveOperation,
      ),
    ),
    GoRoute(
      path: '/client/explore',
      builder: (_, _) => const Scaffold(body: Text('Explore')),
    ),
  ],
);

class _RestoreOnLoad extends StatefulWidget {
  const _RestoreOnLoad({
    required this.service,
    required this.hasActiveOperation,
  });

  final LastVisitedRouteService service;
  final bool hasActiveOperation;

  @override
  State<_RestoreOnLoad> createState() => _RestoreOnLoadState();
}

class _RestoreOnLoadState extends State<_RestoreOnLoad> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        widget.service.restoreAtHome(
          context,
          hasActiveOperation: widget.hasActiveOperation,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('Home'));
}
