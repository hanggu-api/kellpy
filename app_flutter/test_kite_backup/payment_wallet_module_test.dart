import 'dart:convert';

import 'package:flowai/modules/payment_wallet/payment_wallet_models.dart';
import 'package:flowai/modules/payment_wallet/payment_wallet_panel.dart';
import 'package:flowai/modules/payment_wallet/payment_wallet_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> accountResponse() => {
  'schemaVersion': 1,
  'context': 'driver',
  'accounts': [
    {
      'accountId': 'mercadopago-point',
      'context': 'driver',
      'provider': 'mercadopago',
      'capabilities': ['CHARGE', 'POINT', 'UNKNOWN'],
      'status': 'ACTION_REQUIRED',
      'requirements': [
        {
          'id': 'point_terminal',
          'label': 'Selecione uma maquininha',
          'status': 'PENDING',
          'action': 'SELECT_TERMINAL',
        },
      ],
      'actions': ['SELECT_TERMINAL', 'UNKNOWN_ACTION'],
      'updatedAt': null,
    },
  ],
  'updatedAt': '2026-11-25T10:00:00.000Z',
};

Map<String, dynamic> snapshotResponse() => {
  'schemaVersion': 1,
  'walletId': 'wallet_driver_provider-1',
  'currency': 'BRL',
  'availableCents': 1250,
  'pendingCents': 200,
  'blockedCents': 0,
  'balanceMeaning': 'CONFIRMED_DOMAIN_RECEIPTS_NOT_PAYOUT_ELIGIBILITY',
  'payoutTracking': 'STRIPE',
  'actions': ['UNKNOWN_ACTION'],
  'updatedAt': '2026-11-25T10:00:00.000Z',
};

Map<String, dynamic> entriesResponse() => {
  'schemaVersion': 1,
  'entries': [
    {
      'id': 'provider-point:charge-1',
      'occurredAt': '2026-11-25T09:00:00.000Z',
      'kind': 'POINT_CHARGE',
      'status': 'AVAILABLE',
      'amountCents': 1000,
      'feeCents': 0,
      'netCents': 1000,
      'currency': 'BRL',
      'reference': {'type': 'point_charge', 'id': 'charge-1'},
      'description': 'Cobrança Point',
    },
  ],
  'hasMore': false,
  'nextCursor': null,
};

Map<String, dynamic> payoutsResponse() => {
  'schemaVersion': 1,
  'trackingAvailable': true,
  'trackingSource': 'STRIPE',
  'payouts': [],
  'nextCursor': null,
  'hasMore': false,
  'updatedAt': '2026-11-25T10:00:00.000Z',
};

void main() {
  test('drops unknown actions and capabilities from payment-account data', () {
    final manifest = PaymentAccountCollection.fromJson(accountResponse());

    expect(manifest.accounts.single.capabilities, ['CHARGE', 'POINT']);
    expect(manifest.accounts.single.actions, ['SELECT_TERMINAL']);
    expect(
      manifest.accounts.single.requirements.single.action,
      'SELECT_TERMINAL',
    );
  });

  test('rejects invalid wallet currency and negative cent values', () {
    expect(
      () => WalletSnapshot.fromJson({...snapshotResponse(), 'currency': 'USD'}),
      throwsFormatException,
    );
    expect(
      () => WalletSnapshot.fromJson({
        ...snapshotResponse(),
        'availableCents': -1,
      }),
      throwsFormatException,
    );
  });

  test('rejects ledger entries with non-integer financial values', () {
    expect(
      () => WalletEntry.fromJson({
        ...(entriesResponse()['entries'] as List).single,
        'amountCents': 10.5,
      }),
      throwsFormatException,
    );
  });

  test(
    'sends authenticated requests with context and store identity',
    () async {
      http.Request? captured;
      final merchantAccounts = accountResponse()..['context'] = 'merchant';
      ((merchantAccounts['accounts'] as List).single as Map)['context'] =
          'merchant';
      final service = PaymentWalletService(
        tokenProvider: () => 'test-token',
        client: MockClient((request) async {
          captured = request;
          return http.Response(jsonEncode(merchantAccounts), 200);
        }),
      );

      await service.getAccounts(context: 'merchant', storeId: 'store 1');

      expect(captured?.method, 'GET');
      expect(captured?.url.path, '/api/v1/payment-accounts/me');
      expect(captured?.url.queryParameters, {
        'context': 'merchant',
        'storeId': 'store 1',
      });
      expect(captured?.headers['Authorization'], 'Bearer test-token');
      service.dispose();
    },
  );

  test(
    'surfaces Worker errors instead of treating them as empty data',
    () async {
      final service = PaymentWalletService(
        tokenProvider: () => 'test-token',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({'error': 'Acesso financeiro não autorizado.'}),
            403,
          ),
        ),
      );

      await expectLater(
        service.getSnapshot(context: 'merchant', storeId: 'store-1'),
        throwsA(
          isA<PaymentWalletException>().having(
            (error) => error.statusCode,
            'statusCode',
            403,
          ),
        ),
      );
      service.dispose();
    },
  );

  testWidgets('shows read-only receipts without creating payout actions', (
    tester,
  ) async {
    final service = PaymentWalletService(
      tokenProvider: () => 'test-token',
      client: MockClient((request) async {
        final response = switch (request.url.path) {
          '/api/v1/payment-accounts/me' => accountResponse(),
          '/api/v1/wallets/me' => snapshotResponse(),
          '/api/v1/wallets/me/entries' => entriesResponse(),
          '/api/v1/wallets/me/payouts' => payoutsResponse(),
          _ => throw StateError('Unexpected endpoint: ${request.url.path}'),
        };
        return http.Response(jsonEncode(response), 200);
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PaymentWalletPanel(service: service, contextKey: 'driver'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Contas conectadas'), findsOneWidget);
    expect(find.text('Resumo de recebimentos'), findsOneWidget);
    expect(find.text('Movimentações'), findsOneWidget);
    expect(find.text('Repasses existentes'), findsOneWidget);
    expect(
      find.textContaining('não representa saldo liberado para saque'),
      findsOneWidget,
    );
    expect(find.text('Solicitar repasse'), findsNothing);
  });
}
