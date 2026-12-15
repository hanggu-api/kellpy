import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/ride_route_progress.dart';

void main() {
  testWidgets('shows origin and destination as connected route stops', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RideRouteProgress(
            originAddress: 'Rua de origem',
            destinationAddress: 'Rua de destino',
          ),
        ),
      ),
    );

    expect(find.text('Origem'), findsNothing);
    expect(find.text('Rua de origem'), findsOneWidget);
    expect(find.text('Destino'), findsNothing);
    expect(find.text('Rua de destino'), findsOneWidget);
    final originText = tester.widget<Text>(find.text('Rua de origem'));
    expect(originText.style?.fontSize, AppAppearance.fontSizeBody);
    expect(originText.style?.fontWeight, FontWeight.w600);
    expect(
      tester.widget<CustomPaint>(find.byKey(const Key('route-progress-line'))),
      isNotNull,
    );
    final originDot = tester.widget<DecoratedBox>(
      find.byKey(const Key('route-origin-dot')),
    );
    final destinationDot = tester.widget<DecoratedBox>(
      find.byKey(const Key('route-destination-dot')),
    );
    expect((originDot.decoration as BoxDecoration).color, AppAppearance.origem);
    expect(
      (destinationDot.decoration as BoxDecoration).color,
      AppAppearance.destino,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('destination stop responds to taps', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RideRouteProgress(
            originAddress: 'Rua de origem',
            destinationAddress: 'Rua de destino',
            onDestinationTap: () => tapped = true,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Rua de destino'));

    expect(tapped, isTrue);
  });

  testWidgets('can show labeled, multiline route stops in tracking cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RideRouteProgress(
            originAddress: 'Rua de origem',
            destinationAddress: 'Rua de destino com endereço longo',
            showLabels: true,
            maxLines: 2,
          ),
        ),
      ),
    );

    expect(find.text('Origem'), findsOneWidget);
    expect(find.text('Rua de origem'), findsOneWidget);
    expect(find.text('Destino'), findsOneWidget);
    final destination = tester.widget<Text>(
      find.text('Rua de destino com endereço longo'),
    );
    expect(destination.maxLines, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('does not overflow long route addresses with larger text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: const MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(12),
              child: RideRouteProgress(
                originAddress: 'Rua Monteiro Lobato, 65914',
                destinationAddress:
                    'Avenida Dorgival Pinheiro de Sousa, 1178 - Centro, 65901-010',
                originDetail: '0,6 km · ~2 min',
                destinationDetail: '2,8 km · ~6 min',
                showLabels: true,
                maxLines: 2,
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('shows optional distance and time details beside route labels', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RideRouteProgress(
            originAddress: 'Rua de origem',
            destinationAddress: 'Rua de destino',
            originDetail: '2,1 km · 6 min',
            destinationDetail: '4,2 km · 10 min',
            showLabels: true,
          ),
        ),
      ),
    );

    expect(find.text('2,1 km · 6 min'), findsOneWidget);
    expect(find.text('4,2 km · 10 min'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('route progress endpoint colors follow the map palette', () {
    expect(AppAppearance.origem, const Color(0xFFFF3D65));
    expect(AppAppearance.destino, const Color(0xFF4B67CA));
    expect(AppAppearance.mapRouteColor, AppAppearance.origem);
    expect(AppAppearance.mapRouteEndColor, AppAppearance.destino);
    expect(AppAppearance.mapPickupRouteColor, AppAppearance.origem);
    expect(AppAppearance.mapDestinationColor, AppAppearance.destino);
  });
}
