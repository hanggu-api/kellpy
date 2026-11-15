import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/fresh_buyer_storefront_widgets.dart';
import 'package:flowai/widgets/pharmacy_place_page.dart';

String? _testToken() => 'test-token';
void _noop(double lat, double lng) {}

MockClient _mockPharmacyClient({
  List<Map<String, Object?>> categories = const [],
}) => MockClient((request) async {
  if (request.url.path.endsWith('/profile')) {
    return http.Response(
      jsonEncode({
        'name': 'VITTA FARMA POPULAR - FARMÁCIA 24HS',
        'address': 'Av. Pedro Neiva de Santana, 14 - Parque Sanharol',
        'category': 'pharmacy',
        'phone': '5599999999999',
        'openingHours': ['terça-feira: Atendimento 24 horas'],
        'openNow': true,
        'source': 'catalog',
      }),
      200,
    );
  }
  if (request.url.path.endsWith('/menu')) {
    return http.Response(
      jsonEncode({'placeKey': 'catalog:place:vitta', 'categories': categories}),
      200,
    );
  }
  return http.Response('{}', 404);
});

void main() {
  const prediction = PlacePrediction(
    placeId: 'catalog:place:78f28652-550c-4a2c-8d37-414048f68724',
    description: 'Av. Pedro Neiva de Santana, 14 - Parque Sanharol',
    mainText: 'VITTA FARMA POPULAR - FARMÁCIA 24HS',
    meta: {'lat': -5.5094912, 'lng': -47.4560469},
  );

  testWidgets('renders pharmacy products in the Fresh Buyer storefront', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: PharmacyPlacePage(
              prediction: prediction,
              tokenProvider: _testToken,
              onRideHere: _noop,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FreshBuyerEmptyState), findsNothing);
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          FreshBuyerStorefrontTheme.surface,
        );
        expect(
          find.text('VITTA FARMA POPULAR - FARMÁCIA 24HS'),
          findsNWidgets(2),
        );
        expect(find.text('Buscar produtos da farmácia'), findsOneWidget);
        expect(find.text('Chamar carro até aqui'), findsOneWidget);
        expect(find.text('Cuidados com a Pele'), findsWidgets);
        expect(find.text('Higiene e Beleza'), findsWidgets);
        expect(
          find.text('Parafina para Corpo Corpo Dourado 250g'),
          findsOneWidget,
        );
        expect(find.text('Escova Dental Kess Pro 10k 1un'), findsOneWidget);
        expect(find.byType(BottomNavigationBar), findsNothing);
        expect(tester.takeException(), isNull);
      },
      () => _mockPharmacyClient(
        categories: [
          {
            'name': 'Cuidados com a Pele',
            'items': [
              {
                'name': 'Parafina para Corpo Corpo Dourado 250g',
                'description': 'Unidade 250g',
                'price': 'R\$ 33,00',
                'imageUrl': null,
              },
            ],
          },
          {
            'name': 'Higiene e Beleza',
            'items': [
              {
                'name': 'Escova Dental Kess Pro 10k 1un',
                'description': 'Unidade 1un',
                'price': 'R\$ 8,00',
                'imageUrl': null,
              },
            ],
          },
        ],
      ),
    );
  });

  testWidgets('search and category filters update pharmacy products', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: PharmacyPlacePage(
              prediction: prediction,
              tokenProvider: _testToken,
              onRideHere: _noop,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final storefrontSearch = find.byType(TextField);
        await tester.ensureVisible(storefrontSearch);
        await tester.tap(storefrontSearch);
        await tester.pumpAndSettle();

        final search = find.byType(TextField);
        await tester.enterText(search, 'escova');
        await tester.pumpAndSettle();
        expect(find.text('Escova Dental Kess Pro 10k 1un'), findsOneWidget);
        expect(
          find.text('Parafina para Corpo Corpo Dourado 250g'),
          findsNothing,
        );

        await tester.enterText(search, '');
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Fechar busca'));
        await tester.pumpAndSettle();
        final skinCategory = find.descendant(
          of: find.byType(FreshBuyerCategoryCarousel),
          matching: find.text('Cuidados com a Pele'),
        );
        await tester.ensureVisible(skinCategory);
        await tester.tap(skinCategory);
        await tester.pumpAndSettle();

        expect(
          find.text('Parafina para Corpo Corpo Dourado 250g'),
          findsOneWidget,
        );
        expect(find.text('Escova Dental Kess Pro 10k 1un'), findsNothing);
        expect(tester.takeException(), isNull);
      },
      () => _mockPharmacyClient(
        categories: [
          {
            'name': 'Cuidados com a Pele',
            'items': [
              {
                'name': 'Parafina para Corpo Corpo Dourado 250g',
                'description': 'Unidade 250g',
                'price': 'R\$ 33,00',
                'imageUrl': null,
              },
            ],
          },
          {
            'name': 'Higiene e Beleza',
            'items': [
              {
                'name': 'Escova Dental Kess Pro 10k 1un',
                'description': 'Unidade 1un',
                'price': 'R\$ 8,00',
                'imageUrl': null,
              },
            ],
          },
        ],
      ),
    );
  });

  testWidgets('category grid and product cards fit a scaled phone viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
              child: const PharmacyPlacePage(
                prediction: prediction,
                tokenProvider: _testToken,
                onRideHere: _noop,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
        await tester.pumpAndSettle();

        expect(find.byType(FreshBuyerProductCard), findsWidgets);
        expect(tester.takeException(), isNull);
      },
      () => _mockPharmacyClient(
        categories: [
          {
            'name': 'Higiene e Beleza',
            'items': [
              {
                'name':
                    'Produto com nome longo para testar o espaço vertical do cartão',
                'description':
                    'Descrição longa para verificar o layout em fontes ampliadas',
                'price': 'R\$ 10,00',
                'imageUrl': null,
              },
            ],
          },
          for (final name in [
            'Cuidados com a Pele',
            'Mamãe e Bebê',
            'Medicamentos',
          ])
            {
              'name': name,
              'items': [
                {
                  'name': 'Item de teste',
                  'description': '',
                  'price': 'R\$ 5,00',
                  'imageUrl': null,
                },
              ],
            },
        ],
      ),
    );
  });

  testWidgets('shows the pharmacy empty state without hiding search', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: PharmacyPlacePage(
            prediction: prediction,
            tokenProvider: _testToken,
            onRideHere: _noop,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FreshBuyerEmptyState), findsOneWidget);
      expect(find.text('Produtos ainda não disponíveis'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, _mockPharmacyClient);
  });
}
