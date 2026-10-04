import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flowai/services/card_flow_navigation.dart';

void main() {
  testWidgets('uses a fallback route when the card flow was restored at root', (
    tester,
  ) async {
    late GoRouter router;
    router = GoRouter(
      initialLocation: '/client/card-registration',
      routes: [
        GoRoute(
          path: '/client/card-registration',
          builder: (context, state) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => completeCardFlowRoute(
                  context: context,
                  result: const {'saved': true},
                  fallbackRoute: '/client/wallet',
                ),
                child: const Text('Complete'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/client/wallet',
          builder: (context, state) => const Scaffold(body: Text('Wallet')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/client/wallet');
    expect(find.text('Wallet'), findsOneWidget);
  });

  testWidgets('returns the card result when the caller is still on the stack', (
    tester,
  ) async {
    late GoRouter router;
    Object? returnedResult;
    router = GoRouter(
      initialLocation: '/client/wallet',
      routes: [
        GoRoute(
          path: '/client/wallet',
          builder: (context, state) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  router.push<Object?>('/client/card-registration').then((
                    value,
                  ) {
                    returnedResult = value;
                  });
                },
                child: const Text('Open card flow'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/client/card-registration',
          builder: (context, state) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => completeCardFlowRoute(
                  context: context,
                  result: const {'saved': true},
                  fallbackRoute: '/client/wallet',
                ),
                child: const Text('Complete'),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Open card flow'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/client/wallet');
    expect(returnedResult, const {'saved': true});
  });
}
