import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/screens/provider/provider_point_charge.dart';
import 'package:flowai/services/provider_api.dart';

http.Response? _pointReadyResponse(http.Request request) {
  if (request.url.path.endsWith('/provider/status')) {
    return http.Response(
      jsonEncode({
        'configured': true,
        'connected': true,
        'pointReady': true,
        'pointDeviceId': 'point-1',
      }),
      200,
    );
  }
  if (request.url.path.endsWith('/payment-accounts/me/terminals')) {
    return http.Response(
      jsonEncode({
        'selectedDeviceId': 'point-1',
        'devices': [
          {'id': 'point-1', 'operatingMode': 'PDV'},
        ],
      }),
      200,
    );
  }
  return null;
}

Future<void> _submitWithPix(WidgetTester tester) async {
  await tester.tap(find.text('Enviar cobrança'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Pix').last);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('creates and cancels a standalone Point charge', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? submittedBody;
    final client = MockClient((request) async {
      final readinessResponse = _pointReadyResponse(request);
      if (readinessResponse != null) return readinessResponse;
      if (request.method == 'POST' &&
          request.url.path.endsWith('/provider/charges')) {
        submittedBody = jsonDecode(request.body) as Map<String, dynamic>;
        expect(request.headers['idempotency-key'], startsWith('manual-'));
        return http.Response(
          jsonEncode({
            'id': 'charge-1',
            'amount': 1.5,
            'description': 'Venda',
            'status': 'PENDING',
            'orderId': 'order-1',
          }),
          201,
        );
      }
      if (request.method == 'POST' &&
          request.url.path.endsWith('/provider/charges/charge-1/cancel')) {
        return http.Response(
          jsonEncode({
            'id': 'charge-1',
            'amount': 25,
            'description': 'Venda',
            'status': 'FAILED',
            'canceledAt': '2026-10-20T12:00:00.000Z',
          }),
          200,
        );
      }
      return http.Response('unexpected request', 500);
    });
    final api = ProviderApi(token: () => 'test-token', client: client);
    addTearDown(api.dispose);

    final router = GoRouter(
      initialLocation: '/provider/point-charge',
      routes: [
        GoRoute(
          path: '/provider/point-charge',
          builder: (_, _) => ProviderPointChargeScreen(api: api),
        ),
        GoRoute(
          path: '/provider/settings',
          builder: (_, _) => const Scaffold(body: Text('Perfil principal')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('Início'), findsOneWidget);
    expect(find.text('Cobrar'), findsOneWidget);
    expect(find.text('Rede'), findsOneWidget);
    expect(
      tester
          .widget<Transform>(
            find.byKey(const ValueKey('driver-navigation-scale-Cobrar')),
          )
          .transform
          .storage[0],
      1.5,
    );
    await tester.enterText(find.byType(TextField).first, '2500');
    await tester.enterText(find.byType(TextField).last, 'Venda');
    await _submitWithPix(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(submittedBody, {
      'amountCents': 2500,
      'description': 'Venda',
      'pointTender': 'PIX',
    });
    expect(find.text('R\$ 1,50'), findsOneWidget);
    expect(find.text('Aguardando pagamento na maquininha'), findsOneWidget);
    expect(find.text('Se o cliente desistir'), findsOneWidget);
    expect(
      find.textContaining('não é preciso desbloquear a maquininha manualmente'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('Cancelar cobrança'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar cobrança'));
    await tester.pump();
    expect(
      find.textContaining('pode recusar o cancelamento na hora'),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.text('Cancelar cobrança').last).style?.color,
      Colors.white,
    );
    await tester.tap(find.text('Cancelar cobrança').last);
    await tester.pumpAndSettle();

    expect(find.text('Cobrança cancelada'), findsOneWidget);
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    expect(find.text('Perfil principal'), findsOneWidget);
  });

  testWidgets('restores pending charge after preventing a duplicate charge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = MockClient((request) async {
      final readinessResponse = _pointReadyResponse(request);
      if (readinessResponse != null) return readinessResponse;
      if (request.method == 'POST' &&
          request.url.path.endsWith('/provider/charges')) {
        return http.Response(
          jsonEncode({
            'code': 'POINT_CHARGE_ALREADY_PENDING',
            'error':
                'Já existe uma cobrança aguardando pagamento na maquininha.',
          }),
          409,
        );
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('/provider/charges')) {
        return http.Response(
          jsonEncode({
            'charges': [
              {
                'id': 'existing-charge',
                'amount': 25,
                'description': 'Corrida',
                'status': 'PENDING',
                'orderId': 'order-existing',
              },
            ],
          }),
          200,
        );
      }
      if (request.method == 'POST' &&
          request.url.path.endsWith(
            '/provider/charges/existing-charge/cancel',
          )) {
        return http.Response(
          jsonEncode({
            'id': 'existing-charge',
            'amount': 25,
            'description': 'Corrida',
            'status': 'FAILED',
            'canceledAt': '2026-10-20T12:00:00.000Z',
          }),
          200,
        );
      }
      return http.Response('unexpected request', 500);
    });
    final api = ProviderApi(token: () => 'test-token', client: client);
    addTearDown(api.dispose);

    await tester.pumpWidget(
      MaterialApp(home: ProviderPointChargeScreen(api: api)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '2500');
    await _submitWithPix(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(find.text('R\$ 25,00'), findsOneWidget);
    expect(find.text('Aguardando pagamento na maquininha'), findsOneWidget);
    expect(find.text('Cancelar cobrança'), findsOneWidget);

    await tester.ensureVisible(find.text('Cancelar cobrança'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar cobrança'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar cobrança').last);
    await tester.pumpAndSettle();

    expect(find.text('Cobrança cancelada'), findsOneWidget);
  });

  testWidgets('uses a new idempotency key after a definitive rejection', (
    tester,
  ) async {
    final idempotencyKeys = <String?>[];
    var rejected = false;
    final client = MockClient((request) async {
      final readinessResponse = _pointReadyResponse(request);
      if (readinessResponse != null) return readinessResponse;
      if (request.method == 'POST' &&
          request.url.path.endsWith('/provider/charges')) {
        idempotencyKeys.add(request.headers['idempotency-key']);
        if (!rejected) {
          rejected = true;
          return http.Response(
            jsonEncode({
              'error': 'O Mercado Pago recusou a cobrança na maquininha.',
            }),
            502,
          );
        }
        return http.Response(
          jsonEncode({
            'id': 'charge-retry',
            'amount': 25,
            'description': null,
            'status': 'PENDING',
            'orderId': 'order-retry',
          }),
          201,
        );
      }
      return http.Response('unexpected request', 500);
    });
    final api = ProviderApi(token: () => 'test-token', client: client);
    addTearDown(api.dispose);

    await tester.pumpWidget(
      MaterialApp(home: ProviderPointChargeScreen(api: api)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '2500');

    await _submitWithPix(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.text('O Mercado Pago recusou a cobrança na maquininha.'),
      findsOneWidget,
    );

    await _submitWithPix(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(idempotencyKeys, hasLength(2));
    expect(idempotencyKeys.first, isNot(idempotencyKeys.last));
    expect(find.text('Aguardando pagamento na maquininha'), findsOneWidget);
  });

  testWidgets('plays one confirmation sound when polling confirms payment', (
    tester,
  ) async {
    final soundCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemSound.play') soundCalls.add(call);
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    var paid = false;
    final client = MockClient((request) async {
      final readinessResponse = _pointReadyResponse(request);
      if (readinessResponse != null) return readinessResponse;
      if (request.method == 'POST' &&
          request.url.path.endsWith('/provider/charges')) {
        return http.Response(
          jsonEncode({
            'id': 'charge-2',
            'amount': 25,
            'status': 'PENDING',
            'orderId': 'order-2',
          }),
          201,
        );
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('/provider/charges/charge-2')) {
        paid = true;
        return http.Response(
          jsonEncode({
            'id': 'charge-2',
            'amount': 25,
            'status': paid ? 'PAID' : 'PENDING',
            'orderId': 'order-2',
            'paidAt': '2026-10-20T12:00:00.000Z',
          }),
          200,
        );
      }
      return http.Response('unexpected request', 500);
    });
    final api = ProviderApi(token: () => 'test-token', client: client);
    addTearDown(api.dispose);

    await tester.pumpWidget(
      MaterialApp(home: ProviderPointChargeScreen(api: api)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '2500');
    await _submitWithPix(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Pagamento confirmado'), findsOneWidget);
    expect(
      soundCalls.where((call) => '${call.arguments}'.contains('alert')).length,
      1,
    );
  });

  testWidgets('shows Point setup and opens the machine settings when pending', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/provider/status')) {
        return http.Response(
          jsonEncode({
            'configured': true,
            'connected': true,
            'pointReady': false,
            'pointDeviceId': 'point-1',
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/payment-accounts/me/terminals')) {
        return http.Response(
          jsonEncode({
            'selectedDeviceId': 'point-1',
            'devices': [
              {'id': 'point-1', 'operatingMode': 'STANDALONE'},
            ],
          }),
          200,
        );
      }
      return http.Response('unexpected request', 500);
    });
    final api = ProviderApi(token: () => 'test-token', client: client);
    addTearDown(api.dispose);
    final router = GoRouter(
      initialLocation: '/provider/point-charge',
      routes: [
        GoRoute(
          path: '/provider/point-charge',
          builder: (_, _) => ProviderPointChargeScreen(api: api),
        ),
        GoRoute(
          path: '/provider/point',
          builder: (_, _) =>
              const Scaffold(body: Text('Ajustes da maquininha')),
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('Ative o PDV e reinicie a maquininha.'), findsOneWidget);
    expect(find.text('Digite o valor'), findsNothing);
    await tester.tap(find.text('Ajustar agora'));
    await tester.pumpAndSettle();

    expect(find.text('Ajustes da maquininha'), findsOneWidget);
  });
}
