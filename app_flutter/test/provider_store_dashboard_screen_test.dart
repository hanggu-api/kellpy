import 'dart:convert';

import 'package:flowai/screens/provider/provider_store_dashboard_screen.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/optimized_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';

import 'package:flowai/providers/auth_provider.dart';

void main() {
  Future<void> openPayments(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Mais'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merchant-more-payments')));
    await tester.pumpAndSettle();
  }

  testWidgets('explains when a provider has no store linked', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/provider/store-onboarding/catalog')) {
          return http.Response(jsonEncode({'categories': []}), 200);
        }
        if (request.url.path.endsWith('/provider/store-link-requests')) {
          return http.Response(jsonEncode({'request': null}), 200);
        }
        return http.Response(jsonEncode([]), 200);
      }),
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
    expect(find.text('Cadastrar estabelecimento'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Hoje'),
      ),
      findsOneWidget,
    );
    expect(find.text('Pedidos'), findsOneWidget);
    expect(find.text('Relatórios'), findsNothing);
    expect(find.text('Minha loja'), findsOneWidget);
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
    await tester.tapAt(const Offset(600, 100));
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

  testWidgets('merchant can submit a link request and see its pending status', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/provider/stores') &&
            request.method == 'GET') {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/provider/store-link-requests') &&
            request.method == 'GET') {
          return http.Response(jsonEncode({'request': null}), 200);
        }
        if (request.url.path.endsWith('/provider/store-onboarding/catalog')) {
          return http.Response(
            jsonEncode({
              'categories': [
                {
                  'id': 'commerce',
                  'name': 'Loja de produtos',
                  'groupName': 'Comércio',
                  'template': {
                    'capabilities': [
                      'products',
                      'orders',
                      'pickup',
                      'delivery',
                    ],
                    'questions': [],
                  },
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/provider/store-onboarding/places') &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'suggestions': [
                {
                  'mapboxPlaceId': 'mapbox-place-123',
                  'name': 'O Fumaça',
                  'address': 'Av. Dorgival Pinheiro de Sousa, 382',
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path.endsWith(
          '/provider/store-onboarding/places/mapbox-place-123',
        )) {
          return http.Response(
            jsonEncode({
              'place': {
                'mapboxPlaceId': 'mapbox-place-123',
                'name': 'O Fumaça',
                'address': 'Av. Dorgival Pinheiro de Sousa, 382',
                'latitude': -5.526,
                'longitude': -47.478,
                'city': 'Imperatriz',
                'state': 'MA',
              },
              'matches': [],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/provider/store-onboarding/requests') &&
            request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'id': 'request-1',
              'storeName': 'O Fumaça - Beira Rio',
              'storeAddress': 'Av. Dorgival Pinheiro de Sousa, 382',
              'storePhone': '(99) 99999-9999',
              'status': 'PENDING',
              'requestType': 'CREATE',
              'reviewReason': null,
              'createdAt': '2026-11-26T23:00:00.000Z',
              'reviewedAt': null,
            }),
            201,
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

    await tester.tap(find.text('Cadastrar estabelecimento'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText ==
                'Endereço ou nome do estabelecimento',
      ),
      'Av. Dorgival Pinheiro de Sousa',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    await tester.tap(find.text('O Fumaça'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Nome do estabelecimento'),
      'O Fumaça - Beira Rio',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Telefone com DDD'),
      '(99) 99999-9999',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Qual é o ramo do negócio?'),
      'Loja',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Loja de produtos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vender produtos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar para análise'));
    await tester.pumpAndSettle();

    expect(find.text('Cadastro em análise'), findsOneWidget);
    expect(find.text('Atualizar status'), findsOneWidget);
    service.dispose();
  });

  testWidgets('keeps the same four destinations on iOS', (tester) async {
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

    expect(find.text('Hoje'), findsOneWidget);
    expect(find.text('Pedidos'), findsOneWidget);
    expect(find.text('Minha loja'), findsOneWidget);
    expect(find.text('Mais'), findsOneWidget);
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

    expect(find.text('Expedição'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Hoje'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Loja 2'), findsAtLeastNWidgets(1));
    expect(find.text('Smille Foods'), findsNothing);
    expect(
      find.byKey(const ValueKey('merchant-category-orders')),
      findsOneWidget,
    );
    service.dispose();
  });

  testWidgets('keeps Today as the initial view for non-food stores', (
    tester,
  ) async {
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/provider/stores')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'pharmacy-1',
                'slug': 'farmacia-central',
                'name': 'Farmácia Central',
                'type': 'pharmacy',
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
          home: ProviderStoreDashboardScreen(
            service: service,
            skipStartupRouteRestore: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Painel da loja'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('merchant-category-orders')),
      findsOneWidget,
    );
    expect(find.text('Expedição'), findsNothing);
    service.dispose();
  });

  testWidgets('shows products and store orders returned by Cloudflare', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final productActionRequests = <http.Request>[];
    var productIsActive = true;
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
                'imageUrl': 'https://images.example.com/hamburger.jpg',
                'active': productIsActive,
                'categoryId': 'category-1',
              },
              {
                'id': 'product-2',
                'name': 'Café',
                'priceCents': 800,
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
        if (request.url.path.endsWith('/categories')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'category-1',
                'name': 'Lanches',
                'slug': 'lanches',
                'order': 0,
                'active': true,
                'productCount': 1,
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/appointments') ||
            request.url.path.endsWith('/services') ||
            request.url.path.endsWith('/professionals') ||
            request.url.path.endsWith('/availability') ||
            request.url.path.endsWith('/promotions')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/products/product-1')) {
          productActionRequests.add(request);
          if (request.method == 'PATCH') {
            productIsActive =
                (jsonDecode(request.body) as Map<String, dynamic>)['active']
                    as bool;
            return http.Response(
              jsonEncode({
                'id': 'product-1',
                'name': 'Hambúrguer',
                'priceCents': 2500,
                'active': productIsActive,
                'categoryId': 'category-1',
              }),
              200,
            );
          }
          if (request.method == 'DELETE') {
            return http.Response(jsonEncode({'deleted': true}), 200);
          }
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

    expect(find.text('Expedição'), findsOneWidget);
    expect(find.text('1 pedido ativo'), findsOneWidget);
    expect(find.text('Cliente de teste'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Hoje'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Painel da loja'), findsOneWidget);
    expect(find.text('Smille Foods'), findsOneWidget);
    final paymentShortcut = find.byKey(
      const ValueKey('merchant-category-payments'),
    );
    await tester.drag(
      find
          .byWidgetPredicate(
            (widget) =>
                widget is ListView && widget.scrollDirection == Axis.horizontal,
          )
          .first,
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    expect(paymentShortcut, findsOneWidget);
    await tester.tap(paymentShortcut);
    await tester.pumpAndSettle();
    expect(find.text('Meios de recebimento'), findsOneWidget);
    expect(find.text('Mercado Pago para Pix online'), findsOneWidget);
    expect(
      find.text('Mercado Pago Point — maquininha da loja'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Voltar'));
    await tester.pumpAndSettle();

    final orderCard = find.byKey(const ValueKey('merchant-category-orders'));
    expect(orderCard, findsOneWidget);
    expect(
      find.descendant(of: orderCard, matching: find.byType(FaIcon)),
      findsOneWidget,
    );
    await tester.tap(orderCard);
    await tester.pumpAndSettle();
    expect(find.text('Expedição'), findsOneWidget);
    expect(find.byKey(const ValueKey('order-filter-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('order-filter-pending')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('order-filter-preparing')),
      findsOneWidget,
    );
    await tester.tap(find.text('Quadros'));
    await tester.pumpAndSettle();
    expect(find.text('Novos'), findsOneWidget);
    expect(find.text('Em preparo'), findsOneWidget);
    expect(find.text('Cliente de teste'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('order-board')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Prontos'), findsOneWidget);
    await tester.tap(find.text('Expedição'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Minha loja'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('merchant-menu-search')), findsOneWidget);
    expect(find.text('Promoções automáticas'), findsNothing);
    expect(find.text('Pagamentos'), findsNothing);
    expect(find.text('Serviços e profissionais'), findsNothing);
    expect(find.text('Agenda e horários'), findsNothing);
    await tester.drag(
      find.byKey(const ValueKey('merchant-menu-search')),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mais'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merchant-more-promotions')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criar'));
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
        matching: find.text('Minha loja'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Hambúrguer'));
    expect(find.text('Hambúrguer'), findsOneWidget);
    final menuSearch = find.byKey(const ValueKey('merchant-menu-search'));
    await tester.enterText(menuSearch, 'item que não existe');
    await tester.pumpAndSettle();
    expect(find.text('Hambúrguer'), findsNothing);
    await tester.enterText(menuSearch, 'hamb');
    await tester.pumpAndSettle();
    expect(find.text('Hambúrguer'), findsOneWidget);
    expect(find.text('Café'), findsNothing);
    final merchantProductCard = find.byKey(
      const ValueKey('merchant-product-card-product-1'),
    );
    expect(merchantProductCard, findsOneWidget);
    final merchantProductSurface = find.descendant(
      of: merchantProductCard,
      matching: find.byType(Material),
    );
    expect(
      tester.widget<Material>(merchantProductSurface.first).color,
      Colors.grey.shade100,
    );
    await tester.enterText(menuSearch, '');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu-category-category-1')));
    await tester.pumpAndSettle();
    expect(find.text('Hambúrguer'), findsOneWidget);
    expect(find.text('Café'), findsNothing);
    expect(find.byKey(const ValueKey('merchant-edit-store')), findsOneWidget);
    final productActions = find.byTooltip('Mais ações de Hambúrguer');
    await tester.ensureVisible(productActions);
    await tester.tap(productActions);
    await tester.pumpAndSettle();
    expect(find.text('Pausar produto'), findsOneWidget);
    expect(find.text('Arquivar produto'), findsOneWidget);
    await tester.tap(find.text('Pausar produto'));
    await tester.pumpAndSettle();
    expect(productActionRequests, hasLength(1));
    expect(productActionRequests.single.method, 'PATCH');
    expect(jsonDecode(productActionRequests.single.body), {'active': false});

    await tester.ensureVisible(productActions);
    await tester.tap(productActions);
    await tester.pumpAndSettle();
    expect(find.text('Reativar produto'), findsOneWidget);
    await tester.tap(find.text('Reativar produto'));
    await tester.pumpAndSettle();
    expect(productActionRequests, hasLength(2));
    expect(jsonDecode(productActionRequests.last.body), {'active': true});

    final editProduct = merchantProductCard;
    await tester.ensureVisible(editProduct);
    expect(editProduct, findsOneWidget);
    tester.view.physicalSize = const Size(400, 1200);
    await tester.pumpAndSettle();
    await tester.ensureVisible(editProduct);
    await tester.tap(editProduct);
    await tester.pumpAndSettle();
    expect(find.text('Editar produto'), findsOneWidget);
    final galleryPhotos = find.byKey(
      const ValueKey('product-media-gallery-photos'),
    );
    final cameraPhoto = find.byKey(
      const ValueKey('product-media-camera-photo'),
    );
    final galleryVideo = find.byKey(
      const ValueKey('product-media-gallery-video'),
    );
    final cameraVideo = find.byKey(
      const ValueKey('product-media-camera-video'),
    );
    expect(
      tester.getTopLeft(galleryPhotos).dy,
      closeTo(tester.getTopLeft(cameraPhoto).dy, 1),
    );
    expect(
      tester.getTopLeft(galleryVideo).dy,
      closeTo(tester.getTopLeft(cameraVideo).dy, 1),
    );
    expect(
      tester.getTopLeft(galleryVideo).dy,
      greaterThan(tester.getTopLeft(galleryPhotos).dy),
    );
    expect(tester.getSize(galleryPhotos).height, greaterThanOrEqualTo(48));
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: galleryPhotos,
              matching: find.byIcon(Icons.photo_library_outlined),
            ),
          )
          .size,
      16,
    );
    final productMediaCard = find.byKey(
      const ValueKey('product-1:legacy-image'),
    );
    expect(tester.getSize(productMediaCard).width, greaterThan(340));
    final productPhoto = find.descendant(
      of: productMediaCard,
      matching: find.byType(Image),
    );
    expect(tester.getSize(productPhoto).width, greaterThan(340));
    final editPhotoButton = find.byKey(
      const ValueKey('product-media-edit-product-1:legacy-image'),
    );
    expect(editPhotoButton, findsOneWidget);
    expect(tester.getSize(editPhotoButton), const Size(48, 48));
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: editPhotoButton,
              matching: find.byIcon(Icons.edit_outlined),
            ),
          )
          .size,
      16,
    );
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(productActions);
    await tester.tap(productActions);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Arquivar produto'));
    await tester.pumpAndSettle();
    expect(find.text('Arquivar produto?'), findsOneWidget);
    expect(
      find.textContaining('Os pedidos antigos serão preservados.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Arquivar'));
    await tester.pumpAndSettle();
    expect(productActionRequests.last.method, 'DELETE');
    tester.view.physicalSize = const Size(800, 1200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pedidos'));
    await tester.pumpAndSettle();

    expect(find.text('Cliente de teste'), findsOneWidget);
    expect(find.text('Pendente'), findsOneWidget);
    await tester.tap(find.text('Mais'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conta e suporte'));
    await tester.pumpAndSettle();
    expect(find.text('Pagamentos'), findsOneWidget);
    await tester.ensureVisible(find.text('Pagamentos'));
    await tester.tap(find.text('Pagamentos'));
    await tester.pumpAndSettle();
    expect(find.text('Meios de recebimento'), findsOneWidget);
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
    await tester.tap(find.byTooltip('Voltar'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Taxas e entrega'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Taxas e entrega'), findsOneWidget);
    expect(find.text('Editar cardápio'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Mais'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merchant-more-services')));
    await tester.pumpAndSettle();
    expect(find.text('Serviços e profissionais'), findsNWidgets(2));
    expect(find.text('Agenda e horários'), findsNothing);
    expect(find.text('Promoções automáticas'), findsNothing);
    await tester.tap(find.byTooltip('Voltar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merchant-more-agenda')));
    await tester.pumpAndSettle();
    expect(find.text('Agenda e horários'), findsNWidgets(2));
    expect(find.text('Serviços e profissionais'), findsNothing);
    expect(find.text('Promoções automáticas'), findsNothing);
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
        if (request.url.path.endsWith('/payment-accounts/me/terminals')) {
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
    await openPayments(tester);
    await tester.scrollUntilVisible(
      find.text('Testar cobrança de R\$ 1,00'),
      240,
      scrollable: find.byType(Scrollable).first,
    );

    await tester.tap(find.text('Testar cobrança de R\$ 1,00'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pix').last);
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
      'pointTender': 'PIX',
    });
    expect(createRequest.headers['Authorization'], 'Bearer test-session-token');
    expect(createRequest.headers['Idempotency-Key'], isNotEmpty);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Aguardando pagamento na maquininha'), findsOneWidget);
    expect(chargeChecks, 1);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text('Pagamento confirmado'), findsOneWidget);
    expect(chargeChecks, greaterThanOrEqualTo(2));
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
        if (request.url.path.endsWith('/payment-accounts/me/terminals')) {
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
    await openPayments(tester);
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
        if (request.url.path.endsWith('/payment-accounts/me/terminals')) {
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
        if (request.url.path.endsWith(
              '/payment-accounts/me/terminals/activate',
            ) &&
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
    await openPayments(tester);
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
          request.url.path.endsWith('/payment-accounts/me/terminals/activate'),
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
                'pickupEnabled': true,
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
              'hasPreparedFoodMenu': true,
              'pickupEnabled': false,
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
        matching: find.text('Minha loja'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merchant-store-details')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.text('Este negócio oferece cardápio de alimentos preparados'),
    );
    await tester.tap(
      find.text('Este negócio oferece cardápio de alimentos preparados'),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Oferece entrega'));
    await tester.tap(find.text('Oferece entrega'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Aceita retirada na loja'));
    await tester.tap(find.text('Aceita retirada na loja'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Salvar configurações'));
    await tester.tap(find.text('Salvar configurações'));
    await tester.pumpAndSettle();

    expect(find.text('Informe uma taxa maior que R\$ 0,00.'), findsOneWidget);
    expect(requests.any((request) => request.method == 'PATCH'), isFalse);

    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        'Taxa de entrega paga pelo cliente (R\$)',
      ),
      '5,00',
    );
    await tester.ensureVisible(find.text('Salvar configurações'));
    await tester.tap(find.text('Salvar configurações'));
    await tester.pumpAndSettle();

    final update = requests.singleWhere((request) => request.method == 'PATCH');
    expect(jsonDecode(update.body), containsPair('deliveryEnabled', true));
    expect(jsonDecode(update.body), containsPair('hasPreparedFoodMenu', true));
    expect(jsonDecode(update.body), containsPair('deliveryFeeCents', 500));
    expect(jsonDecode(update.body), containsPair('pickupEnabled', false));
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
    var categoryCreated = false;
    var categoryDeleted = false;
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
          categoryCreated = true;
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
        if (request.method == 'PATCH' &&
            request.url.path.endsWith('/categories/category-1')) {
          final values = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 'category-1',
              'name': 'Lanches',
              'slug': 'lanches',
              'order': 0,
              'active': values['active'] ?? true,
            }),
            200,
          );
        }
        if (request.method == 'DELETE' &&
            request.url.path.endsWith('/categories/category-1')) {
          categoryDeleted = true;
          return http.Response(jsonEncode({'id': 'category-1'}), 200);
        }
        if (request.url.path.endsWith('/products')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'product-1',
                'name': 'Hambúrguer',
                'priceCents': 2500,
                'imageUrl': 'https://example.test/hamburguer.jpg',
                'categoryId': 'category-1',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/orders') ||
            request.url.path.endsWith('/appointments') ||
            request.url.path.endsWith('/services') ||
            request.url.path.endsWith('/professionals') ||
            request.url.path.endsWith('/availability') ||
            request.url.path.endsWith('/promotions')) {
          return http.Response(jsonEncode([]), 200);
        }
        if (request.url.path.endsWith('/categories')) {
          if (!categoryCreated) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'category-0',
                  'name': 'Bebidas',
                  'slug': 'bebidas',
                  'order': 0,
                  'active': true,
                  'productCount': 0,
                },
              ]),
              200,
            );
          }
          final updates = requests
              .where(
                (request) =>
                    request.method == 'PATCH' &&
                    request.url.path.endsWith('/categories/category-1'),
              )
              .toList();
          final active = updates.isEmpty
              ? true
              : (jsonDecode(updates.last.body)
                            as Map<String, dynamic>)['active']
                        as bool? ??
                    true;
          return http.Response(
            jsonEncode([
              {
                'id': 'category-0',
                'name': 'Bebidas',
                'slug': 'bebidas',
                'order': 0,
                'active': true,
                'productCount': 0,
              },
              {
                'id': 'category-1',
                'name': 'Lanches',
                'slug': 'lanches',
                'order': 1,
                'imageUrl': 'https://example.test/categoria-lanches.jpg',
                'active': categoryDeleted ? false : active,
                'productCount': categoryDeleted ? 0 : 1,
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
        matching: find.text('Minha loja'),
      ),
    );
    await tester.pumpAndSettle();
    final dashboardPrimary = Theme.of(
      tester.element(find.byType(NavigationBar)),
    ).colorScheme.primary;
    await tester.ensureVisible(find.byKey(const ValueKey('menu-category-add')));
    await tester.tap(find.byKey(const ValueKey('menu-category-add')));
    await tester.pumpAndSettle();

    expect(find.text('Nova categoria'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(
      Theme.of(tester.element(find.byType(AppBar))).colorScheme.primary,
      dashboardPrimary,
    );
    expect(tester.getSize(find.byType(ListView).last).height, greaterThan(0));
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Banco de imagens'), findsOneWidget);
    expect(find.text('Galeria'), findsOneWidget);
    expect(find.text('Câmera'), findsOneWidget);
    expect(find.text('Pizza'), findsOneWidget);
    expect(find.text('Hambúrguer'), findsOneWidget);
    expect(find.text('Refrigerante'), findsOneWidget);
    expect(find.text('Suco'), findsOneWidget);
    expect(find.byTooltip('Voltar'), findsOneWidget);
    await tester.tap(find.byTooltip('Voltar'));
    await tester.pumpAndSettle();
    expect(find.text('Nova categoria'), findsNothing);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('menu-category-add')),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('menu-category-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Nome da categoria'),
      'Lanches',
    );
    await tester.tap(find.byKey(const ValueKey('category-reorder-button')));
    await tester.pumpAndSettle();
    expect(find.text('Reordenar categorias'), findsOneWidget);
    expect(find.text('Bebidas'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('category-order-position-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usar esta ordem'));
    await tester.pumpAndSettle();
    expect(find.text('1 de 2 categorias'), findsOneWidget);
    await tester.tap(find.text('Salvar categoria'));
    await tester.pumpAndSettle();

    final saveRequest = requests.singleWhere(
      (request) =>
          request.method == 'POST' && request.url.path.endsWith('/categories'),
    );
    expect(jsonDecode(saveRequest.body), containsPair('name', 'Lanches'));
    final reorderRequest = requests.singleWhere(
      (request) =>
          request.method == 'PUT' &&
          request.url.path.endsWith('/categories/order'),
    );
    expect(
      jsonDecode(reorderRequest.body),
      containsPair('categoryIds', ['category-1', 'category-0']),
    );
    expect(find.text('Categoria salva.'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('merchant-manage-categories')),
    );
    await tester.tap(find.byKey(const ValueKey('merchant-manage-categories')));
    await tester.pumpAndSettle();
    expect(find.text('Gerenciar categorias'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    final categoryImage = tester.widget<OptimizedNetworkImage>(
      find.byKey(const ValueKey('manage-category-image-category-1')),
    );
    expect(categoryImage.src, 'https://example.test/categoria-lanches.jpg');
    expect(
      find.byKey(const ValueKey('manage-category-edit-category-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('manage-category-toggle-category-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('manage-category-delete-category-1')),
      findsOneWidget,
    );
    final categoryDragHandle = find.descendant(
      of: find.byKey(const ValueKey('manage-category-reorder-category-0')),
      matching: find.byIcon(Icons.drag_indicator),
    );
    final dragStart = tester.getCenter(categoryDragHandle);
    final dragEnd = tester.getCenter(
      find.byKey(const ValueKey('manage-category-category-1')),
    );
    await tester.dragFrom(dragStart, dragEnd - dragStart);
    await tester.pumpAndSettle();
    final managerReorderRequests = requests
        .where(
          (request) =>
              request.method == 'PUT' &&
              request.url.path.endsWith('/categories/order'),
        )
        .toList(growable: false);
    expect(managerReorderRequests, hasLength(2));
    expect(
      jsonDecode(managerReorderRequests.last.body),
      containsPair('categoryIds', ['category-1', 'category-0']),
    );
    await tester.tap(
      find.byKey(const ValueKey('manage-category-toggle-category-1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Inativa · 1 produto'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('manage-category-edit-category-1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Editar categoria'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      false,
    );
    await tester.tap(find.byType(SwitchListTile));
    await tester.tap(find.text('Salvar categoria'));
    await tester.pumpAndSettle();

    final updateRequests = requests
        .where(
          (request) =>
              request.method == 'PATCH' &&
              request.url.path.endsWith('/categories/category-1'),
        )
        .toList();
    expect(
      jsonDecode(updateRequests.first.body),
      containsPair('active', false),
    );
    expect(jsonDecode(updateRequests.last.body), containsPair('active', true));
    expect(find.text('Gerenciar categorias'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('manage-category-delete-category-1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Excluir categoria?'), findsOneWidget);
    expect(
      find.text(
        'A categoria ficará inativa. 1 produto continuará na loja, mas ficará sem categoria. Você poderá ativá-la novamente depois.',
      ),
      findsOneWidget,
    );
    expect(
      requests.any(
        (request) =>
            request.method == 'DELETE' &&
            request.url.path.endsWith('/categories/category-1'),
      ),
      isFalse,
    );
    await tester.tap(find.text('Excluir categoria'));
    await tester.pumpAndSettle();
    expect(
      requests.any(
        (request) =>
            request.method == 'DELETE' &&
            request.url.path.endsWith('/categories/category-1'),
      ),
      isTrue,
    );
    expect(find.text('Inativa · 0 produtos'), findsOneWidget);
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
              ...List.generate(
                40,
                (index) => {
                  'id': 'order-completed-$index',
                  'status': 'COMPLETED',
                  'totalCents': 2500,
                  'deliveryMethod': 'PICKUP',
                  'createdAt': '2026-11-11T12:00:00.000Z',
                  'customerName': 'Cliente finalizado $index',
                },
              ),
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
    expect(find.text('Expedição'), findsOneWidget);
    expect(find.text('Cliente finalizado 39'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Finalizados'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Finalizados'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Cliente finalizado 39'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cliente finalizado 39'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Cancelados'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cancelados'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Cliente cancelado'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cliente cancelado'), findsOneWidget);
    service.dispose();
  });

  testWidgets('shows store decision actions for a cancellation request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var status = 'CANCELLATION_PENDING';
    Map<String, dynamic>? decision;
    final service = StoreService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/provider/stores')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'store-cancel',
                'slug': 'store-cancel',
                'name': 'Loja de teste',
                'type': 'food',
                'status': 'active',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/orders') && request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'order-cancel-1',
                'status': status,
                'totalCents': 2500,
                'deliveryMethod': 'DELIVERY',
                'createdAt': '2026-11-12T12:00:00.000Z',
                'customerName': 'Cliente',
                'cancellationApprovalRequired': true,
                'items': [],
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/orders/order-cancel-1/cancellation') &&
            request.method == 'PATCH') {
          decision = jsonDecode(request.body) as Map<String, dynamic>;
          status = 'CANCELLED';
          return http.Response(jsonEncode({'status': 'CANCELLED'}), 200);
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
    addTearDown(service.dispose);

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

    expect(
      find.text('O cliente solicitou o cancelamento deste pedido.'),
      findsOneWidget,
    );
    final approveButton = find.text('Aceitar cancelamento');
    await tester.ensureVisible(approveButton);
    await tester.tap(approveButton);
    await tester.pumpAndSettle();
    expect(find.text('Aceitar cancelamento?'), findsOneWidget);
    await tester.tap(find.text('Aceitar cancelamento').last);
    await tester.pumpAndSettle();

    expect(decision, {'decision': 'APPROVE'});
    expect(status, 'CANCELLED');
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
