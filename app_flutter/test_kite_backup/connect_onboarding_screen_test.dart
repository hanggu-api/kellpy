import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/provider/connect_onboarding_screen.dart';
import 'package:flowai/services/provider_api.dart';

void main() {
  testWidgets('shows Stripe-held ride earnings before Connect is configured', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/payments/connect/status')) {
        return http.Response(
          jsonEncode({
            'connected': false,
            'transfersEnabled': false,
            'onboardingError': {
              'message':
                  'A Stripe não aceitou o telefone. Confira o número completo com DDD e tente novamente.',
            },
            'pendingConnectPayoutAmountCents': 9500,
            'pendingConnectPayoutCount': 1,
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/payments/connect/onboard')) {
        return http.Response(
          jsonEncode({'profile': null, 'consentAccepted': false}),
          200,
        );
      }
      return http.Response('Not found', 404);
    });
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(home: ConnectOnboardingScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
        'Você tem 1 corrida com R\$ 95,00 aguardando a configuração da conta de recebimento Stripe.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'A Stripe não aceitou o telefone. Confira o número completo com DDD',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows a clearly labeled demo and records only simulated payouts', (
    tester,
  ) async {
    var faceVerified = false;
    final calls = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      calls.add('${request.method} $path');
      if (path.endsWith('/payments/connect/status')) {
        return http.Response(
          jsonEncode({
            'demoMode': true,
            'connected': false,
            'transfersEnabled': false,
            'faceVerified': faceVerified,
            'simulatedPayouts': faceVerified
                ? [
                    {
                      'id': 'demo-payout-1',
                      'amountCents': 5000,
                      'currency': 'brl',
                      'createdAt': '2026-10-08T18:01:00.000Z',
                    },
                  ]
                : [],
          }),
          200,
        );
      }
      if (path.endsWith('/payments/connect/demo/face-verification')) {
        faceVerified = true;
        return http.Response(
          jsonEncode({'verified': true, 'simulated': true}),
          200,
        );
      }
      if (path.endsWith('/payments/connect/demo/payouts')) {
        expect(jsonDecode(request.body), {'amountCents': 5000});
        return http.Response(
          jsonEncode({
            'id': 'demo-payout-1',
            'amountCents': 5000,
            'currency': 'brl',
            'createdAt': '2026-10-08T18:01:00.000Z',
            'simulated': true,
            'label': 'Repasse simulado — sem movimentação financeira',
          }),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('Not found', 404);
    });
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(home: ConnectOnboardingScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Validação facial (demonstração)'), findsOneWidget);
    expect(
      find.textContaining('Não captura imagem, não confirma sua identidade'),
      findsOneWidget,
    );
    expect(find.text('Simular validação facial'), findsOneWidget);

    await tester.tap(find.text('Simular validação facial'));
    await tester.pumpAndSettle();
    expect(find.text('Etapa facial demonstrativa concluída'), findsOneWidget);
    expect(find.text('Simular repasse'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '50,00');
    await tester.tap(find.text('Simular repasse'));
    await tester.pumpAndSettle();

    expect(
      calls.any((call) => call.endsWith('/payments/connect/demo/payouts')),
      isTrue,
    );
    await tester.scrollUntilVisible(
      find.text('Histórico de demonstração'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('Repasse simulado — sem movimentação financeira'),
      findsOneWidget,
    );
    expect(
      calls.any((call) => call.endsWith('/payments/connect/onboard')),
      isFalse,
    );
  });

  testWidgets('restores saved Connect details and shows friendly requirements', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/payments/connect/onboard')) {
        return http.Response(
          jsonEncode({
            'profile': {
              'givenName': 'Maria',
              'surname': 'Silva',
              'dateOfBirth': '1990-04-12',
              'politicalExposure': 'none',
              'cpf': '52998224725',
              'address': {
                'line1': 'Rua das Flores',
                'number': '123',
                'complement': 'Casa 2',
                'city': 'São Paulo',
                'state': 'SP',
                'postalCode': '01001000',
              },
              'bank': {
                'bankCode': '110',
                'branchNumber': '0000',
                'accountNumber': '000123',
                'accountDigit': '4',
              },
            },
            'consentAccepted': true,
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/payments/connect/status')) {
        return http.Response(
          jsonEncode({
            'connected': true,
            'transfersEnabled': false,
            'requirementsDue': [
              'identity.individual.documents.primary_verification',
            ],
            'requirementsPastDue': ['identity.individual.address'],
            'requirementsPendingVerification': ['Análise de identidade'],
            'requirementsEventuallyDue': [
              'identity.individual.date_of_birth',
            ],
            'requirementErrors': [
              {
                'requirement': 'identity.individual.id_numbers[0].value',
                'reason': 'O CPF não corresponde ao documento.',
                'code': 'verification_failed',
              },
            ],
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(home: ConnectOnboardingScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.controller?.text == 'Rua das Flores',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField && widget.controller?.text == '000123',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        '• Envie um documento oficial com foto para confirmar sua identidade.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('identity.individual.documents.primary_verification'),
      findsNothing,
    );
    expect(find.text('Pendências atrasadas'), findsOneWidget);
    expect(find.text('Informações em análise pela Stripe'), findsOneWidget);
    expect(
      find.text('Informações solicitadas para uma etapa futura'),
      findsOneWidget,
    );
    expect(find.text('A Stripe encontrou estes problemas:'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsOneWidget);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isTrue,
    );
  });
}
