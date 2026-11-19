import 'dart:convert';

import 'package:flowai/screens/provider/provider_store_dashboard_screen.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/backend_storefront_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:flowai/providers/auth_provider.dart';

void main() {
  testWidgets('explains when a provider has no store linked', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = StoreService(
      client: MockClient((_) async => http.Response(jsonEncode([]), 200)),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: ProviderStoreDashboardScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nenhuma loja vinculada'), findsOneWidget);
    expect(find.text('Atualizar'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Início'),
      ),
      findsOneWidget,
    );
    expect(find.text('Pedidos'), findsOneWidget);
    expect(find.text('Relatórios'), findsNothing);
    expect(find.text('Loja'), findsOneWidget);
    expect(find.text('Mais'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(NavigationRail))).colorScheme.primary,
      AppAppearance.primary,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Mais'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Relatórios'), findsOneWidget);
    expect(find.text('Conta e suporte'), findsOneWidget);
    await tester.tap(find.text('Conta e suporte'));
    await tester.pumpAndSettle();
    expect(find.text('Ajuda e suporte'), findsOneWidget);
    expect(find.text('Dados pessoais'), findsOneWidget);
    expect(find.text('Segurança'), findsOneWidget);
    expect(find.text('Sair da conta'), findsOneWidget);
    expect(find.byTooltip('Editar dados pessoais'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('merchant-profile-avatar-edit')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tirar foto'), findsOneWidget);
    expect(find.text('Escolher da galeria'), findsOneWidget);
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sair da conta'));
    await tester.pumpAndSettle();

    final logoutDialog = find.byType(Dialog);
    expect(logoutDialog, findsOneWidget);
    expect(tester.getSize(logoutDialog), const Size(1200, 900));
    expect(find.text('Deseja sair da sua conta?'), findsOneWidget);
    await tester.tap(find.text('Continuar na conta'));
    await tester.pumpAndSettle();

    expect(find.text('Sair da conta'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Excluir minha conta'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Excluir minha conta'), findsOneWidget);
    service.dispose();
  });

  testWidgets('keeps the existing five destinations on iOS', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = StoreService(
      client: MockClient((_) async => http.Response(jsonEncode([]), 200)),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: ProviderStoreDashboardScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Relatórios'), findsOneWidget);
    expect(find.text('Suporte'), findsOneWidget);
    expect(find.text('Mais'), findsNothing);
    service.dispose();
  });

  testWidgets('opens promotion metrics from the Android More menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final promotionAnalyticsRequests = <Uri>[];
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/provider/stores')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'store-1',
                'slug': 'smille-foods',
                'name': 'Smille Foods',
                'type': 'food',
                'status': 'active',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/promotion-analytics')) {
          promotionAnalyticsRequests.add(request.url);
          return http.Response(
            jsonEncode({
              'period': '7d',
              'from': '2026-11-11',
              'through': '2026-11-17',
              'summary': {
                'views': 12,
                'clicks': 5,
                'orders': 2,
                'redemptions': 3,
                'revenueCents': 5100,
              },
              'promotions': [
                {
                  'id': 'promotion-1',
                  'name': 'Oferta da semana',
                  'productId': 'product-1',
                  'productName': 'Hambúrguer',
                  'discountType': 'PERCENT',
                  'discountValue': 15,
                  'active': true,
                  'views': 8,
                  'clicks': 3,
                  'orders': 1,
                  'redemptions': 2,
                  'revenueCents': 3400,
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': false,
              'connected': false,
              'pointReady': false,
              'applicationFeeCents': 50,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago')) {
          return http.Response(
            jsonEncode({'configured': false, 'connected': false}),
            200,
          );
        }
        if (request.url.path.endsWith('/analytics')) {
          return http.Response(jsonEncode({}), 200);
        }
        return http.Response(jsonEncode([]), 200);
      }),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: ProviderStoreDashboardScreen(
            service: service,
            skipStartupRouteRestore: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Mais'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merchant-more-promotions')));
    await tester.pumpAndSettle();

    expect(promotionAnalyticsRequests, hasLength(1));
    expect(find.text('Painel de promoções'), findsAtLeastNWidgets(1));
    expect(find.text('Visualizações únicas'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Oferta da semana'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Oferta da semana'), findsOneWidget);
    expect(find.text('3 cliques'), findsOneWidget);
    service.dispose();
  });

  testWidgets('selects the store from an OAuth callback', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/provider/stores')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'store-1',
                'slug': 'smille-foods',
                'name': 'Smille Foods',
                'type': 'food',
                'status': 'active',
              },
              {
                'id': 'store-2',
                'slug': 'store-two',
                'name': 'Loja 2',
                'type': 'food',
                'status': 'active',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': false,
              'connected': false,
              'pointReady': false,
              'applicationFeeCents': 50,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago')) {
          return http.Response(
            jsonEncode({'configured': false, 'connected': false}),
            200,
          );
        }
        if (request.url.path.endsWith('/analytics')) {
          return http.Response(jsonEncode({}), 200);
        }
        return http.Response(jsonEncode([]), 200);
      }),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: ProviderStoreDashboardScreen(
            service: service,
            preferredStoreId: 'store-2',
            skipStartupRouteRestore: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Loja 2'), findsAtLeastNWidgets(1));
    expect(find.text('Smille Foods'), findsNothing);
    for (final key in const [
      'merchant-action-orders',
      'merchant-action-store',
      'merchant-action-couriers',
      'merchant-action-reports',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget);
    }

    await tester.tap(find.byKey(const ValueKey('merchant-action-reports')));
    await tester.pumpAndSettle();
    expect(find.text('Desempenho da loja'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byTooltip('Voltar'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merchant-action-store')));
    await tester.pumpAndSettle();
    expect(find.text('Dados e aparência'), findsOneWidget);
    service.dispose();
  });

  testWidgets('shows products and store orders returned by Cloudflare', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/provider/stores')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'store-1',
                'slug': 'smille-foods',
                'name': 'Smille Foods',
                'type': 'food',
                'status': 'active',
                'deliveryEnabled': true,
                'deliveryFeeCents': 500,
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/products')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'product-1',
                'name': 'Hambúrguer',
                'priceCents': 2500,
                'active': true,
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': false,
              'connected': false,
              'pointReady': false,
              'applicationFeeCents': 50,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago')) {
          return http.Response(
            jsonEncode({'configured': false, 'connected': false}),
            200,
          );
        }
        if (request.url.path.endsWith('/analytics')) {
          return http.Response(jsonEncode({}), 200);
        }
        if (request.url.path.endsWith('/categories') ||
            request.url.path.endsWith('/appointments') ||
            request.url.path.endsWith('/services') ||
            request.url.path.endsWith('/professionals') ||
            request.url.path.endsWith('/availability') ||
            request.url.path.endsWith('/promotions')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/orders')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'order-12345678',
                'status': 'PENDING',
                'totalCents': 2500,
                'deliveryMethod': 'PICKUP',
                'createdAt': '2026-11-07T12:00:00.000Z',
                'customerName': 'Cliente de teste',
                'items': [
                  {
                    'productName': 'Hambúrguer',
                    'quantity': 1,
                    'unitPriceCents': 2500,
                  },
                ],
              },
            ]),
            200,
          );
        }
        return http.Response(jsonEncode({}), 200);
      }),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ProviderStoreDashboardScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Smille Foods'), findsOneWidget);
    expect(find.text('Painel da loja'), findsOneWidget);
    expect(find.text('Resumo de hoje'), findsOneWidget);
    expect(find.text('Faturamento hoje'), findsOneWidget);
    expect(find.text('Destaque seu negócio'), findsOneWidget);
    final orderCard = find.byKey(const ValueKey('merchant-action-orders'));
    expect(
      find.ancestor(
        of: orderCard,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Material &&
              widget.color == AppAppearance.neutralSurface,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: orderCard,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color ==
                  AppAppearance.neutralSurface,
        ),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('merchant-store-logo-edit')));
    await tester.pumpAndSettle();
    expect(find.text('Tirar foto'), findsOneWidget);
    expect(find.text('Escolher da galeria'), findsOneWidget);
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merchant-view-storefront')));
    await tester.pumpAndSettle();
    final storefront = tester.widget<BackendStorefrontPage>(
      find.byType(BackendStorefrontPage),
    );
    expect(storefront.slug, 'smille-foods');
    Navigator.of(tester.element(find.byType(BackendStorefrontPage))).pop();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criar promoção'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byType(Scaffold).last,
        matching: find.text('Criar promoção'),
      ),
      findsOneWidget,
    );
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byTooltip('Fechar'), findsOneWidget);
    expect(find.text('Voltar'), findsOneWidget);
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Criar promoção'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Nome da promoção'),
      'Oferta especial',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Desconto (%)'),
      '15',
    );
    await tester.ensureVisible(find.text('Salvar'));
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(find.text('Arte da promoção'), findsOneWidget);
    expect(find.text('15% OFF'), findsOneWidget);
    final artworkImage = find.byKey(
      const ValueKey('promotion-artwork-product-image'),
    );
    expect(artworkImage, findsOneWidget);
    expect(tester.getSize(artworkImage).width, greaterThan(100));
    final artworkPreview = tester.getSize(
      find.byKey(const ValueKey('promotion-artwork-preview-size')),
    );
    expect(artworkPreview.width, greaterThan(100));
    expect(artworkPreview.height, greaterThan(100));
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(800, 1200);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Loja'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Hambúrguer'));
    expect(find.text('Hambúrguer'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Mercado Pago para Pix online'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Mercado Pago para Pix online'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Mercado Pago Point — maquininha da loja'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Mercado Pago Point — maquininha da loja'),
      findsOneWidget,
    );
    await tester.tap(find.text('Pedidos'));
    await tester.pumpAndSettle();

    expect(find.text('Cliente de teste'), findsOneWidget);
    expect(find.text('Pendente'), findsOneWidget);
    expect(find.text('Segure 3s para Aceito'), findsOneWidget);
    await tester.tap(find.text('Mais'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conta e suporte'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Taxas e entrega'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Taxas e entrega'), findsOneWidget);
    expect(find.text('Editar cardápio'), findsOneWidget);
    service.dispose();
  });

  testWidgets('sends and checks a real one-real Point test charge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <http.Request>[];
    var chargeChecks = 0;
    final service = StoreService(
      tokenProvider: () => 'test-session-token',
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/provider/stores')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'store-1',
                'slug': 'smille-foods',
                'name': 'Smille Foods',
                'type': 'food',
                'status': 'active',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': true,
              'connected': true,
              'pointReady': true,
              'pointDeviceId': 'POS-1',
              'applicationFeeCents': 50,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point/devices')) {
          return http.Response(
            jsonEncode({
              'devices': [
                {'id': 'POS-1', 'operatingMode': 'PDV'},
              ],
              'selectedDeviceId': 'POS-1',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point/charges') &&
            request.method == 'GET') {
          return http.Response(jsonEncode({'charge': null}), 200);
        }
        if (request.url.path.endsWith('/mercadopago')) {
          return http.Response(
            jsonEncode({'configured': true, 'connected': false}),
            200,
          );
        }
        if (request.url.path.endsWith('/analytics')) {
          return http.Response(jsonEncode({}), 200);
        }
        if (request.url.path.endsWith('/charges') && request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'chargeId': 'charge-test-1',
              'paymentStatus': 'PENDING',
              'amountCents': 100,
              'description': 'Teste Point da loja',
            }),
            201,
          );
        }
        if (request.url.path.endsWith('/charges/charge-test-1')) {
          chargeChecks++;
          return http.Response(
            jsonEncode({
              'chargeId': 'charge-test-1',
              'paymentStatus': chargeChecks == 1 ? 'PENDING' : 'PAID',
              'amountCents': 100,
              'description': 'Teste Point da loja',
            }),
            200,
          );
        }
        return http.Response(jsonEncode([]), 200);
      }),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ProviderStoreDashboardScreen(
            service: service,
            skipStartupRouteRestore: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Loja'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Testar cobrança de R\$ 1,00'),
      240,
      scrollable: find.byType(Scrollable).first,
    );

    await tester.tap(find.text('Testar cobrança de R\$ 1,00'));
    await tester.pumpAndSettle();
    expect(find.text('Enviar teste para a maquininha?'), findsOneWidget);
    await tester.tap(find.text('Enviar R\$ 1,00'));
    await tester.pumpAndSettle();

    expect(find.text('Aguardando pagamento na maquininha'), findsOneWidget);
    final createRequest = requests.singleWhere(
      (request) =>
          request.method == 'POST' &&
          request.url.path.endsWith('/mercadopago-point/charges'),
    );
    expect(jsonDecode(createRequest.body), {
      'amountCents': 100,
      'description': 'Teste Point da loja',
    });
    expect(createRequest.headers['Authorization'], 'Bearer test-session-token');
    expect(createRequest.headers['Idempotency-Key'], isNotEmpty);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Aguardando pagamento na maquininha'), findsOneWidget);
    expect(chargeChecks, 1);

    await tester.ensureVisible(find.text('Atualizar cobrança'));
    await tester.tap(find.text('Atualizar cobrança'));
    await tester.pumpAndSettle();

    expect(find.text('Pagamento confirmado'), findsOneWidget);
    expect(chargeChecks, 2);
    expect(
      requests.any(
        (request) =>
            request.method == 'GET' &&
            request.url.path.endsWith('/charges/charge-test-1'),
      ),
      isTrue,
    );
    service.dispose();
  });

  testWidgets('restores a pending Point charge after app restart', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <http.Request>[];
    final pendingCharge = {
      'chargeId': 'restored-charge-1',
      'pointOrderId': 'restored-order-1',
      'paymentStatus': 'PENDING',
      'amountCents': 100,
      'description': 'Teste Point da loja',
    };
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/provider/stores')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'store-1',
                'slug': 'smille-foods',
                'name': 'Smille Foods',
                'type': 'food',
                'status': 'active',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': true,
              'connected': true,
              'pointReady': true,
              'pointDeviceId': 'POS-1',
              'applicationFeeCents': 50,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point/devices')) {
          return http.Response(
            jsonEncode({
              'devices': [
                {'id': 'POS-1', 'operatingMode': 'PDV'},
              ],
              'selectedDeviceId': 'POS-1',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point/charges') &&
            request.method == 'GET') {
          return http.Response(jsonEncode({'charge': pendingCharge}), 200);
        }
        if (request.url.path.endsWith('/charges/restored-charge-1')) {
          return http.Response(jsonEncode(pendingCharge), 200);
        }
        if (request.url.path.endsWith('/mercadopago')) {
          return http.Response(
            jsonEncode({'configured': true, 'connected': false}),
            200,
          );
        }
        if (request.url.path.endsWith('/analytics')) {
          return http.Response(jsonEncode({}), 200);
        }
        return http.Response(jsonEncode([]), 200);
      }),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ProviderStoreDashboardScreen(
            service: service,
            skipStartupRouteRestore: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Loja'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Aguardando pagamento na maquininha'),
      240,
      scrollable: find.byType(Scrollable).first,
    );

    expect(
      find.text(
        'A cobrança está na maquininha. Pague nela e não envie '
        'outra enquanto esta estiver pendente.',
      ),
      findsOneWidget,
    );
    final testButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Testar cobrança de R\$ 1,00'),
    );
    expect(testButton.onPressed, isNull);
    await tester.ensureVisible(find.text('Atualizar cobrança'));
    await tester.tap(find.text('Atualizar cobrança'));
    await tester.pumpAndSettle();
    expect(
      requests.any(
        (request) =>
            request.method == 'POST' &&
            request.url.path.endsWith('/mercadopago-point/charges'),
      ),
      isFalse,
    );
    service.dispose();
  });

  testWidgets('requires consent and terminal restart before store Point use', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/provider/stores')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'store-1',
                'slug': 'smille-foods',
                'name': 'Smille Foods',
                'type': 'food',
                'status': 'active',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': true,
              'connected': true,
              'pointReady': true,
              'pointDeviceId': 'POS-1',
              'applicationFeeCents': 50,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point/devices')) {
          return http.Response(
            jsonEncode({
              'devices': [
                {'id': 'POS-1', 'operatingMode': 'STANDALONE'},
              ],
              'selectedDeviceId': 'POS-1',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/device/activation') &&
            request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'deviceId': 'POS-1',
              'operatingMode': 'PDV',
              'restartMayBeRequired': true,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point/charges') &&
            request.method == 'GET') {
          return http.Response(jsonEncode({'charge': null}), 200);
        }
        if (request.url.path.endsWith('/mercadopago')) {
          return http.Response(
            jsonEncode({'configured': true, 'connected': false}),
            200,
          );
        }
        if (request.url.path.endsWith('/analytics')) {
          return http.Response(jsonEncode({}), 200);
        }
        return http.Response(jsonEncode([]), 200);
      }),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ProviderStoreDashboardScreen(
            service: service,
            skipStartupRouteRestore: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Loja'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Ativar modo PDV'),
      240,
      scrollable: find.byType(Scrollable).first,
    );

    await tester.tap(find.text('Ativar modo PDV').first);
    await tester.pumpAndSettle();
    expect(find.text('Ativar modo PDV?'), findsOneWidget);
    await tester.tap(find.text('Ativar modo PDV').last);
    await tester.pumpAndSettle();

    final activationRequest = requests.singleWhere(
      (request) =>
          request.method == 'POST' &&
          request.url.path.endsWith('/mercadopago-point/device/activation'),
    );
    expect(jsonDecode(activationRequest.body), {
      'deviceId': 'POS-1',
      'consent': true,
    });
    expect(find.text('Reinicie a maquininha'), findsOneWidget);
    expect(
      find.textContaining('Desligue e ligue a maquininha'),
      findsOneWidget,
    );
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();

    expect(find.textContaining('pronta em modo PDV'), findsOneWidget);
    expect(
      requests.any(
        (request) =>
            request.method == 'POST' &&
            request.url.path.endsWith('/mercadopago-point/charges'),
      ),
      isFalse,
    );
    service.dispose();
  });

  testWidgets('requires a delivery fee before enabling store delivery', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/provider/stores') &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'pharmacy-1',
                'slug': 'farmacia-central',
                'name': 'Farmácia Central',
                'type': 'pharmacy',
                'status': 'active',
                'brandColor': '#6426d6',
                'deliveryEnabled': false,
                'deliveryFeeCents': 0,
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/products') ||
            request.url.path.endsWith('/orders')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/analytics')) {
          return http.Response(jsonEncode({}), 200);
        }
        if (request.url.path.endsWith('/categories') ||
            request.url.path.endsWith('/appointments') ||
            request.url.path.endsWith('/services') ||
            request.url.path.endsWith('/professionals') ||
            request.url.path.endsWith('/availability') ||
            request.url.path.endsWith('/promotions')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': false,
              'connected': false,
              'pointReady': false,
              'applicationFeeCents': 50,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago')) {
          return http.Response(
            jsonEncode({'configured': false, 'connected': false}),
            200,
          );
        }
        if (request.method == 'PATCH' &&
            request.url.path.endsWith('/provider/stores/pharmacy-1')) {
          return http.Response(
            jsonEncode({
              'id': 'pharmacy-1',
              'slug': 'farmacia-central',
              'name': 'Farmácia Central',
              'type': 'pharmacy',
              'status': 'active',
              'deliveryEnabled': true,
              'deliveryFeeCents': 500,
              'deliveryFeeMode': 'FIXED',
              'deliveryFreeDistanceMeters': 0,
              'location': {'address': 'Rua das Flores, 10'},
              'categories': [],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ProviderStoreDashboardScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Loja'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merchant-store-details')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Oferece entrega'));
    await tester.tap(find.text('Oferece entrega'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Salvar configurações'));
    await tester.tap(find.text('Salvar configurações'));
    await tester.pumpAndSettle();

    expect(find.text('Informe uma taxa maior que R\$ 0,00.'), findsOneWidget);
    expect(requests.any((request) => request.method == 'PATCH'), isFalse);

    await tester.enterText(find.byType(TextFormField).at(5), '5,00');
    await tester.ensureVisible(find.text('Salvar configurações'));
    await tester.tap(find.text('Salvar configurações'));
    await tester.pumpAndSettle();

    final update = requests.singleWhere((request) => request.method == 'PATCH');
    expect(jsonDecode(update.body), containsPair('deliveryEnabled', true));
    expect(jsonDecode(update.body), containsPair('deliveryFeeCents', 500));
    expect(find.text('Dados da loja atualizados.'), findsOneWidget);
    service.dispose();
  });

  testWidgets('opens category editing as a full-screen page and saves it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <http.Request>[];
    final service = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/provider/stores') &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'store-1',
                'slug': 'smille-foods',
                'name': 'Smille Foods',
                'type': 'food',
                'status': 'active',
                'deliveryEnabled': true,
                'deliveryFeeCents': 500,
              },
            ]),
            200,
          );
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/categories')) {
          return http.Response(
            jsonEncode({
              'id': 'category-1',
              'name': 'Lanches',
              'slug': 'lanches',
              'order': 0,
              'active': true,
            }),
            201,
          );
        }
        if (request.url.path.endsWith('/products') ||
            request.url.path.endsWith('/orders') ||
            request.url.path.endsWith('/appointments') ||
            request.url.path.endsWith('/services') ||
            request.url.path.endsWith('/professionals') ||
            request.url.path.endsWith('/availability') ||
            request.url.path.endsWith('/promotions')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/categories')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'category-1',
                'name': 'Lanches',
                'slug': 'lanches',
                'order': 0,
                'active': true,
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': false,
              'connected': false,
              'pointReady': false,
              'applicationFeeCents': 50,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago')) {
          return http.Response(
            jsonEncode({'configured': false, 'connected': false}),
            200,
          );
        }
        if (request.url.path.endsWith('/analytics')) {
          return http.Response(jsonEncode({}), 200);
        }
        return http.Response('{}', 200);
      }),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ProviderStoreDashboardScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Loja'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Adicionar categoria'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Adicionar categoria'));
    await tester.pumpAndSettle();

    expect(find.text('Nova categoria'), findsOneWidget);
    expect(find.text('Banco de imagens'), findsOneWidget);
    expect(find.text('Galeria'), findsOneWidget);
    expect(find.text('Câmera'), findsOneWidget);
    expect(find.text('Pizza'), findsOneWidget);
    expect(find.text('Hambúrguer'), findsOneWidget);
    expect(find.text('Refrigerante'), findsOneWidget);
    expect(find.text('Suco'), findsOneWidget);
    expect(find.byTooltip('Fechar'), findsOneWidget);
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();
    expect(find.text('Nova categoria'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Adicionar categoria'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Adicionar categoria'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Nome da categoria'),
      'Lanches',
    );
    await tester.tap(find.text('Salvar categoria'));
    await tester.pumpAndSettle();

    final saveRequest = requests.singleWhere(
      (request) =>
          request.method == 'POST' && request.url.path.endsWith('/categories'),
    );
    expect(jsonDecode(saveRequest.body), containsPair('name', 'Lanches'));
    expect(find.text('Categoria salva.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    service.dispose();
  });

  testWidgets('keeps completed and cancelled orders out of Home', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/provider/stores') &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'store-orders',
                'slug': 'store-orders',
                'name': 'Loja pedidos',
                'type': 'food',
                'status': 'active',
                'deliveryEnabled': true,
                'deliveryFeeCents': 500,
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/orders')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'order-active-1',
                'status': 'PREPARING',
                'totalCents': 2500,
                'deliveryMethod': 'PICKUP',
                'createdAt': '2026-11-12T12:00:00.000Z',
                'customerName': 'Cliente ativo',
              },
              {
                'id': 'order-completed-1',
                'status': 'COMPLETED',
                'totalCents': 2500,
                'deliveryMethod': 'PICKUP',
                'createdAt': '2026-11-11T12:00:00.000Z',
                'customerName': 'Cliente finalizado',
              },
              {
                'id': 'order-cancelled-1',
                'status': 'CANCELLED',
                'totalCents': 2500,
                'deliveryMethod': 'PICKUP',
                'createdAt': '2026-11-10T12:00:00.000Z',
                'customerName': 'Cliente cancelado',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/products') ||
            request.url.path.endsWith('/categories') ||
            request.url.path.endsWith('/appointments') ||
            request.url.path.endsWith('/services') ||
            request.url.path.endsWith('/professionals') ||
            request.url.path.endsWith('/availability') ||
            request.url.path.endsWith('/promotions')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': false,
              'connected': false,
              'pointReady': false,
              'applicationFeeCents': 50,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago')) {
          return http.Response(
            jsonEncode({'configured': false, 'connected': false}),
            200,
          );
        }
        if (request.url.path.endsWith('/analytics')) {
          return http.Response(jsonEncode({}), 200);
        }
        return http.Response('{}', 200);
      }),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ProviderStoreDashboardScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cliente ativo'), findsOneWidget);
    expect(find.text('Cliente finalizado'), findsNothing);
    expect(find.text('Cliente cancelado'), findsNothing);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Pedidos'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pedidos em andamento'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Cliente finalizado'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Finalizados'), findsOneWidget);
    expect(find.text('Cliente finalizado'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Cliente cancelado'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cancelados'), findsOneWidget);
    expect(find.text('Cliente cancelado'), findsOneWidget);
    service.dispose();
  });

  testWidgets('advances one order stage only after holding for three seconds', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var status = 'PENDING';
    final statusUpdates = <Map<String, dynamic>>[];
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/provider/stores') &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'store-hold',
                'slug': 'store-hold',
                'name': 'Loja hold',
                'type': 'food',
                'status': 'active',
                'deliveryEnabled': true,
                'deliveryFeeCents': 500,
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/orders') && request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'order-hold-1',
                'status': status,
                'totalCents': 2500,
                'deliveryMethod': 'PICKUP',
                'createdAt': '2026-11-12T12:00:00.000Z',
                'customerName': 'Cliente em espera',
              },
            ]),
            200,
          );
        }
        if (request.method == 'PATCH' &&
            request.url.path.endsWith(
              '/provider/stores/store-hold/orders/order-hold-1',
            )) {
          final update = jsonDecode(request.body) as Map<String, dynamic>;
          statusUpdates.add(update);
          status = update['status'] as String;
          return http.Response('{}', 200);
        }
        if (request.url.path.endsWith('/products') ||
            request.url.path.endsWith('/categories') ||
            request.url.path.endsWith('/appointments') ||
            request.url.path.endsWith('/services') ||
            request.url.path.endsWith('/professionals') ||
            request.url.path.endsWith('/availability') ||
            request.url.path.endsWith('/promotions')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/mercadopago-point')) {
          return http.Response(
            jsonEncode({
              'configured': false,
              'connected': false,
              'pointReady': false,
              'applicationFeeCents': 50,
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/mercadopago')) {
          return http.Response(
            jsonEncode({'configured': false, 'connected': false}),
            200,
          );
        }
        if (request.url.path.endsWith('/analytics')) {
          return http.Response(jsonEncode({}), 200);
        }
        return http.Response('{}', 200);
      }),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          home: ProviderStoreDashboardScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Pedidos'),
      ),
    );
    await tester.pumpAndSettle();
    final holdButton = find.byIcon(Icons.touch_app_rounded);
    await tester.ensureVisible(holdButton);
    final firstAttempt = await tester.startGesture(
      tester.getCenter(holdButton),
    );
    await tester.pump(const Duration(seconds: 2));
    await firstAttempt.up();
    await tester.pumpAndSettle();
    expect(statusUpdates, isEmpty);

    final secondAttempt = await tester.startGesture(
      tester.getCenter(holdButton),
    );
    await tester.pump(const Duration(seconds: 3));
    await secondAttempt.up();
    await tester.pumpAndSettle();

    expect(statusUpdates, [containsPair('status', 'ACCEPTED')]);
    expect(find.text('Aceito'), findsOneWidget);
    expect(tester.takeException(), isNull);
    service.dispose();
  });
}
