import 'dart:convert';

import 'package:flowai/models/service_model.dart';
import 'package:flowai/providers/service_provider.dart';
import 'package:flowai/screens/client/ride_rating.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('shows driver and vehicle and submits selected quick response', (
    tester,
  ) async {
    Map<String, dynamic>? submittedReview;
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((request) async {
        submittedReview = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{}', 201);
      }),
    );
    addTearDown(provider.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RideRatingForm(
                serviceId: 'ride-1',
                assignedDriver: const AssignedDriver(
                  id: 'driver-1',
                  name: 'Maria Silva',
                  vehicleType: 'carro',
                  vehicleBrand: 'Toyota',
                  vehicleModel: 'Corolla',
                  vehicleColor: 'Prata',
                  vehicleYear: '2024',
                  vehiclePlate: 'ABC1D23',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Enviar avaliação'));
    await tester.pumpAndSettle();

    expect(find.text('Maria Silva'), findsOneWidget);
    expect(find.textContaining('Toyota'), findsOneWidget);
    expect(find.textContaining('ABC1D23'), findsOneWidget);

    await tester.ensureVisible(find.text('Motorista educado'));
    await tester.tap(find.text('Motorista educado'));
    await tester.ensureVisible(find.text('Enviar avaliação'));
    await tester.tap(find.text('Enviar avaliação'));
    await tester.pumpAndSettle();

    expect(submittedReview?['rating'], 5);
    expect(submittedReview?['comment'], 'Motorista educado');
  });

  testWidgets('provider rates passenger with passenger details', (
    tester,
  ) async {
    Map<String, dynamic>? submittedReview;
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((request) async {
        submittedReview = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{}', 201);
      }),
    );
    addTearDown(provider.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RideRatingForm(
                serviceId: 'ride-2',
                forPassenger: true,
                passengerName: 'Mariana Silva',
                passengerTrips: 12,
                passengerRating: 4.8,
                passengerRatingCount: 5,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Mariana Silva'), findsOneWidget);
    expect(find.text('12 viagens • 4.8 ★'), findsOneWidget);

    await tester.ensureVisible(find.text('Enviar avaliação'));
    await tester.tap(find.text('Pontual'));
    await tester.tap(find.text('Enviar avaliação'));
    await tester.pumpAndSettle();

    expect(submittedReview?['subject'], 'PROVIDER_TO_CLIENT');
    expect(submittedReview?['rating'], 5);
    expect(submittedReview?['comment'], 'Pontual');
  });
}
