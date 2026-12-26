import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:flowai/screens/client/client_service_professionals_screen.dart';

void main() {
  testWidgets('builds nearby professionals lazily', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final professionals = List.generate(
      40,
      (index) => <String, dynamic>{
        'name': 'Profissional $index',
        'professionName': 'Serviço geral',
      },
    );
    final router = GoRouter(
      initialLocation: '/client/service-professionals',
      routes: [
        GoRoute(
          path: '/client/service-professionals',
          builder: (context, state) => ClientServiceProfessionalsScreen(
            initialProfessionals: professionals,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('Profissional 39'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Profissional 39'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Profissional 39'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
