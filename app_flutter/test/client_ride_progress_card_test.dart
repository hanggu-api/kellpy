import 'package:flowai/widgets/client_ride_progress_card.dart';
import 'package:flowai/widgets/ride_progress_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shared ride progress card renders stage and trip metrics', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RideProgressCard(
            title: 'A caminho do passageiro',
            description: 'Siga pelo mapa até o local de embarque.',
            icon: Icons.directions_car_filled_rounded,
            accent: Colors.blue,
            metrics: [
              RideProgressMetric(
                icon: Icons.route_rounded,
                label: 'Até o passageiro',
                value: '2,4 km',
              ),
              RideProgressMetric(
                icon: Icons.schedule_rounded,
                label: 'Chegada estimada',
                value: '8 min',
              ),
            ],
            cardKey: ValueKey('driver-ride-progress-card'),
          ),
        ),
      ),
    );

    expect(find.text('A caminho do passageiro'), findsOneWidget);
    expect(
      find.text('Siga pelo mapa até o local de embarque.'),
      findsOneWidget,
    );
    expect(find.text('2,4 km'), findsOneWidget);
    expect(find.text('8 min'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('driver-ride-progress-card')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows approach ETA without a step or progress section', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClientRideProgressCard(
            status: 'ACCEPTED',
            remainingDistanceKm: 2.4,
            remainingMinutes: 8,
            speedKmh: 18,
          ),
        ),
      ),
    );

    expect(find.text('Motorista a caminho'), findsOneWidget);
    expect(find.text('2 km 400 m'), findsOneWidget);
    expect(find.text('8 min'), findsOneWidget);
    expect(find.text('18 km/h'), findsOneWidget);
    expect(find.textContaining('Etapa '), findsNothing);
    expect(find.textContaining('%'), findsNothing);
    expect(
      find.byKey(const ValueKey('client-ride-progress-indicator')),
      findsNothing,
    );
  });

  testWidgets('shows compact live distance and ETA beside the approach title', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClientRideProgressCard(
            status: 'ACCEPTED',
            titleOnly: true,
            remainingDistanceKm: 1.234,
            remainingMinutes: 3,
            speedKmh: 18,
          ),
        ),
      ),
    );

    expect(find.text('Motorista a caminho'), findsOneWidget);
    expect(find.text('1 km 234 m'), findsOneWidget);
    expect(find.text('3 min'), findsOneWidget);
    expect(find.text('18 km/h'), findsNothing);
    expect(
      find.byKey(const ValueKey('client-ride-progress-card')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('formats distances below one kilometer in whole meters', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClientRideProgressCard(
            status: 'ACCEPTED',
            titleOnly: true,
            remainingDistanceKm: 0.999,
            remainingMinutes: 1,
          ),
        ),
      ),
    );

    expect(find.text('999 m'), findsOneWidget);
    expect(find.text('1 min'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits compact approach metrics on a narrow screen', (
    tester,
  ) async {
    final originalSize = tester.view.physicalSize;
    final originalPixelRatio = tester.view.devicePixelRatio;
    addTearDown(() {
      tester.view
        ..physicalSize = originalSize
        ..devicePixelRatio = originalPixelRatio;
    });
    tester.view
      ..physicalSize = const Size(320, 800)
      ..devicePixelRatio = 1;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(8),
            child: ClientRideProgressCard(
              status: 'ACCEPTED',
              titleOnly: true,
              remainingDistanceKm: 2.4,
              remainingMinutes: 8,
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('changes to pickup instructions after driver arrives', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClientRideProgressCard(status: 'ARRIVED', hasStartPin: true),
        ),
      ),
    );

    expect(find.text('Motorista chegou'), findsOneWidget);
    expect(
      find.text('Confira o veículo e informe o PIN antes de embarcar.'),
      findsOneWidget,
    );
    expect(find.text('Distância restante'), findsNothing);
    expect(find.text('Chegada estimada'), findsNothing);
    expect(find.textContaining('Etapa '), findsNothing);
  });

  testWidgets('arrival status and PIN share a row with PIN aligned right', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: ClientRideArrivalActionRow(startPin: '914'),
          ),
        ),
      ),
    );

    final status = find.text('Motorista chegou');
    final pin = find.byKey(const ValueKey('arrival-start-pin-badge'));
    expect(status, findsOneWidget);
    expect(pin, findsOneWidget);
    expect(
      find.byKey(const ValueKey('client-home-find-driver-ar')),
      findsNothing,
    );
    expect(find.text('Localizar carro'), findsNothing);

    final statusRect = tester.getRect(status);
    final pinRect = tester.getRect(pin);
    final rowRect = tester.getRect(
      find.byKey(const ValueKey('client-ride-arrival-action-row')),
    );
    expect((statusRect.center.dy - pinRect.center.dy).abs(), lessThan(2));
    expect(pinRect.right, closeTo(rowRect.right, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows completed payment confirmation', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClientRideProgressCard(
            status: 'COMPLETED',
            paymentStatus: 'PAID',
          ),
        ),
      ),
    );

    expect(find.text('Viagem concluída'), findsOneWidget);
    expect(
      find.text('Pagamento confirmado. Obrigado por viajar conosco.'),
      findsOneWidget,
    );
    expect(find.textContaining('Etapa '), findsNothing);
  });

  testWidgets('keeps current status text without the progress card', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClientRideProgressCard(status: 'IN_PROGRESS', titleOnly: true),
        ),
      ),
    );

    expect(find.text('Viagem em andamento'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('client-ride-progress-card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('client-ride-progress-indicator')),
      findsNothing,
    );
    expect(find.text('Etapa 4 de 5 · Em viagem'), findsNothing);
  });

  testWidgets('fits narrow screens with all approach metrics', (tester) async {
    final originalSize = tester.view.physicalSize;
    final originalPixelRatio = tester.view.devicePixelRatio;
    addTearDown(() {
      tester.view
        ..physicalSize = originalSize
        ..devicePixelRatio = originalPixelRatio;
    });
    tester.view
      ..physicalSize = const Size(320, 800)
      ..devicePixelRatio = 1;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(8),
            child: ClientRideProgressCard(
              status: 'ACCEPTED',
              vehicleLabel: 'Moto',
              fareAmount: 123.45,
              remainingDistanceKm: 2.4,
              remainingMinutes: 8,
              speedKmh: 18,
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
