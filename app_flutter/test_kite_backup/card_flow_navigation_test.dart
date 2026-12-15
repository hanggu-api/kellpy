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

  testWidgets(
    'returns from ride card registration with the ride screen intact',
    (tester) async {
      late GoRouter router;
      bool? cardSaved;
      router = GoRouter(
        initialLocation: '/client/home',
        routes: [
          GoRoute(
            path: '/client/home',
            builder: (context, state) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    openCardRegistrationForRide(context).then((saved) {
                      cardSaved = saved;
                    });
                  },
                  child: const Text('Solicitação preservada'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/client/mercadopago-card',
            builder: (context, state) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => completeCardFlowRoute(
                    context: context,
                    result: true,
                    fallbackRoute: '/client/home',
                  ),
                  child: Text('Cadastro de cartão: ${state.extra}'),
                ),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.tap(find.text('Solicitação preservada'));
      await tester.pumpAndSettle();
      expect(find.text('Cadastro de cartão: true'), findsOneWidget);

      await tester.tap(find.text('Cadastro de cartão: true'));
      await tester.pumpAndSettle();

      expect(router.state.uri.path, '/client/home');
      expect(find.text('Solicitação preservada'), findsOneWidget);
      expect(cardSaved, isTrue);
    },
  );

  testWidgets('keeps the ride flow when card registration is canceled', (
    tester,
  ) async {
    late GoRouter router;
    bool? cardSaved;
    router = GoRouter(
      initialLocation: '/client/home',
      routes: [
        GoRoute(
          path: '/client/home',
          builder: (context, state) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  openCardRegistrationForRide(context).then((saved) {
                    cardSaved = saved;
                  });
                },
                child: const Text('Solicitação preservada'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/client/mercadopago-card',
          builder: (context, state) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => context.pop(false),
                child: const Text('Cancelar cadastro'),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Solicitação preservada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar cadastro'));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/client/home');
    expect(find.text('Solicitação preservada'), findsOneWidget);
    expect(cardSaved, isFalse);
  });
}
