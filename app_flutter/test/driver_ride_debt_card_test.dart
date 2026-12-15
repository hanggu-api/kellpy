import 'dart:convert';

import 'package:flowai/providers/service_provider.dart';
import 'package:flowai/widgets/driver_ride_debt_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('pays a partial driver fee through Pix', (tester) async {
    var paymentStarted = false;
    final service = ServiceProvider(
      () => 'token',
      client: MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.endsWith('/ride-debts/me')) {
          return http.Response(
            jsonEncode({
              'debts': [
                {
                  'paymentType': 'DRIVER_PLATFORM_FEE',
                  'creditorProviderId': null,
                  'amountCents': 1250,
                },
              ],
              'availableCreditCents': 200,
              'pendingPayments': [],
            }),
            200,
          );
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/ride-debts/payments')) {
          paymentStarted = true;
          expect(jsonDecode(request.body), {'amountCents': 500});
          expect(
            request.headers['Idempotency-Key'],
            startsWith('ride-debt-driver:'),
          );
          return http.Response(
            jsonEncode({
              'payment': {
                'id': 'driver-payment-1',
                'paymentType': 'DRIVER_PLATFORM_FEE',
                'amountCents': 500,
                'status': 'PENDING',
                'qrCode': 'pix-copy-code',
              },
            }),
            200,
          );
        }
        throw StateError(
          'Unexpected request: ${request.method} ${request.url}',
        );
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DriverRideDebtCard(service: service)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pendente: R\$ 12,50'), findsOneWidget);
    expect(find.text('Crédito disponível: R\$ 2,00'), findsOneWidget);

    await tester.tap(find.text('Pagar com Pix'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('driver-ride-debt-amount')),
      '5,00',
    );
    await tester.tap(
      find.byKey(const ValueKey('driver-ride-debt-confirm-amount')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(paymentStarted, isTrue);
    expect(find.text('Pague com Pix'), findsOneWidget);
    expect(find.text('pix-copy-code'), findsOneWidget);

    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
  });

  testWidgets('resumes an existing driver Pix without creating another', (
    tester,
  ) async {
    final service = ServiceProvider(
      () => 'token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, endsWith('/ride-debts/me'));
        return http.Response(
          jsonEncode({
            'debts': [],
            'availableCreditCents': 0,
            'pendingPayments': [
              {
                'id': 'existing-driver-payment',
                'paymentType': 'DRIVER_PLATFORM_FEE',
                'amountCents': 1250,
                'status': 'PENDING',
                'qrCode': 'existing-pix-code',
              },
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DriverRideDebtCard(service: service)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continuar Pix pendente'));
    await tester.pumpAndSettle();

    expect(find.text('existing-pix-code'), findsOneWidget);

    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
  });
}
