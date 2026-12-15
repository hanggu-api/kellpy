import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flowai/theme/brand_theme.dart';
import 'package:flowai/widgets/ride_radar_find_button.dart';

void main() {
  testWidgets('labels the vehicle and opens its ride radar', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: RideRadarFindButton(
              rideId: 'active-ride-id',
              category: 'carro',
            ),
          ),
        ),
        GoRoute(
          path: '/client/ride-radar/:id',
          builder: (_, state) =>
              Scaffold(body: Text('Radar ${state.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    expect(find.text('Localizar carro'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('client-home-find-driver-ar')));
    await tester.pumpAndSettle();

    expect(find.text('Radar active-ride-id'), findsOneWidget);
  });

  testWidgets('labels a motorcycle as moto', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RideRadarFindButton(rideId: 'ride-id', category: 'Moto'),
        ),
      ),
    );

    expect(find.text('Localizar moto'), findsOneWidget);
  });

  testWidgets('compact button retains its label and minimum touch height', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 132,
            child: RideRadarFindButton(
              rideId: 'ride-id',
              category: 'carro',
              compact: true,
            ),
          ),
        ),
      ),
    );

    final buttonFinder = find.byKey(
      const ValueKey('client-home-find-driver-ar'),
    );
    final button = tester.widget<OutlinedButton>(buttonFinder);
    expect(find.text('Localizar carro'), findsOneWidget);
    expect(tester.getSize(buttonFinder).height, greaterThanOrEqualTo(48));
    expect(button.style!.backgroundColor!.resolve({}), Colors.transparent);
    expect(button.style!.foregroundColor!.resolve({}), BrandColors.primary);
    expect(
      button.style!.side!.resolve({}),
      const BorderSide(color: BrandColors.primary, width: 1.5),
    );
    expect(button.style!.textStyle!.resolve({})!.fontSize, 13);
    expect(tester.takeException(), isNull);
  });
}
