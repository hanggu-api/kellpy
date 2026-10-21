import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/theme/brand_theme.dart';
import 'package:flowai/widgets/place_detail_scaffold.dart';
import 'package:flowai/widgets/pharmacy_place_page.dart';

String? _testToken() => 'test-token';
void _noop(double lat, double lng) {}

MockClient _mockPharmacyClient({
  String? phone = '5599999999999',
  List<String> openingHours = const ['terça-feira: Atendimento 24 horas'],
  List<Map<String, Object?>> categories = const [],
}) => MockClient((request) async {
  if (request.url.path.endsWith('/profile')) {
    return http.Response(
      jsonEncode({
        'name': 'VITTA FARMA POPULAR - FARMÁCIA 24HS',
        'address': 'Av. Pedro Neiva de Santana, 14 - Parque Sanharol',
        'category': 'pharmacy',
        'phone': phone,
        'openingHours': openingHours,
        'openNow': true,
        'source': 'catalog',
      }),
      200,
    );
  }
  if (request.url.path.endsWith('/menu')) {
    return http.Response(
      jsonEncode({
        'placeKey': 'catalog:place:vitta',
        'source': 'ifood',
        'sourceLabel': 'iFood (paginas salvas em 14/10/2026)',
        'itemCount': categories.fold<int>(
          0,
          (acc, c) => acc + ((c['items'] as List).length),
        ),
        'categories': categories,
      }),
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

  testWidgets('renders pharmacy products, category thumbnails and search', (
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

        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          BrandColors.background,
        );
        expect(
          tester
              .widget<TextField>(find.byType(TextField))
              .decoration
              ?.fillColor,
          BrandColors.inputBackground,
        );
        final rideButton = find
            .ancestor(
              of: find.text('Chamar carro ate aqui'),
              matching: find.byType(Material),
            )
            .first;
        expect(tester.widget<Material>(rideButton).color, BrandColors.primary);
        expect(find.byType(TextField), findsOneWidget);
        expect(
          tester.getBottomLeft(find.text('Chamar carro ate aqui')).dy,
          lessThan(tester.getTopLeft(find.byType(TextField)).dy),
        );
        expect(find.byTooltip('Ver rota no mapa'), findsOneWidget);
        expect(find.byTooltip('Conversar no WhatsApp'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is IconButton &&
                widget.icon is Image &&
                widget.style?.backgroundColor?.resolve({}) ==
                    Colors.transparent,
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                widget.image is AssetImage &&
                (widget.image as AssetImage).assetName ==
                    'assets/icon/icons8-whatsapp-50.png',
          ),
          findsOneWidget,
        );
        expect(find.byType(CircleAvatar), findsNWidgets(2));
        expect(
          find.text('Av. Pedro Neiva de Santana, 14 - Parque Sanharol'),
          findsNothing,
        );

        // Categorias aparecem no atalho e no título da seção.
        expect(find.text('Cuidados com a Pele'), findsNWidgets(2));
        expect(find.text('Higiene e Beleza'), findsNWidgets(2));
        expect(
          find.text('Parafina para Corpo Corpo Dourado 250g'),
          findsOneWidget,
        );
        expect(find.text('Unidade 250g'), findsOneWidget);
        expect(find.text('R\$ 33,00'), findsOneWidget);
        expect(find.text('Escova Dental Kess Pro 10k 1un'), findsOneWidget);

        // Cada produto entra na sacola para envio do pedido em conjunto.
        expect(find.text('Adicionar'), findsNWidgets(3));
        // Placeholders da capa, miniaturas e cards sem imagem.
        expect(find.byIcon(Icons.medication_rounded), findsNWidgets(6));

        await tester.enterText(find.byType(TextField), 'escova');
        await tester.pumpAndSettle();
        expect(find.text('Escova Dental Kess Pro 10k 1un'), findsOneWidget);
        expect(
          find.text('Parafina para Corpo Corpo Dourado 250g'),
          findsNothing,
        );
        await tester.enterText(find.byType(TextField), '');
        await tester.pumpAndSettle();

        // Horarios vem do perfil (resumo unico) — abaixo dos cards, precisa rolar.
        expect(find.byType(CustomScrollView), findsOneWidget);
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -4000),
        );
        await tester.pumpAndSettle();
        expect(find.text('Horarios'), findsOneWidget);
        // Resumo de abertura (openNow=true) mostra "Aberta ...".
        expect(find.textContaining('Aberta'), findsNWidgets(2));
        final openStatus = find.textContaining('Aberta').first;
        final statusContainer = find
            .ancestor(of: openStatus, matching: find.byType(Container))
            .first;
        expect(
          (tester.widget<Container>(statusContainer).decoration!
                  as BoxDecoration)
              .color,
          Colors.transparent,
        );
        expect(
          tester.widget<Text>(openStatus).style?.color,
          BrandColors.positive,
        );
        expect(find.text('Chamar carro ate aqui'), findsOneWidget);
      },
      () => _mockPharmacyClient(
        categories: const [
          {
            'name': 'Cuidados com a Pele',
            'items': [
              {
                'name': 'Parafina para Corpo Corpo Dourado 250g',
                'description': 'Unidade 250g',
                'price': 'R\$ 33,00',
                'priceOriginal': null,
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
                'priceOriginal': null,
                'imageUrl': '/geo/places/menu/photo/vitta_teste.jpg',
              },
              {
                'name': 'Creme Hidratante Teste 200ml',
                'description': 'Frasco 200ml',
                'price': 'R\$ 25,00',
                'priceOriginal': null,
                'imageUrl': null,
              },
            ],
          },
        ],
      ),
    );
  });

  testWidgets('"Ver todos" carrega todos os produtos da categoria', (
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

        // 250 itens: o carrossel mostra destaques e informa a contagem real.
        // (a lista horizontal e preguicosa: so os cards no viewport
        // do teste existem na arvore.)
        expect(find.text('Ver todos (250)'), findsOneWidget);
        expect(find.text('Produto Destaque 1'), findsOneWidget);
        expect(find.text('Produto Destaque 250'), findsNothing);
        expect(find.text('Adicionar'), findsWidgets);

        // A secao fica abaixo da capa/perfil: rola ate os destaques.
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
        await tester.pumpAndSettle();

        // Abrir a tela dedicada com o total carregado da categoria.
        await tester.tap(find.text('Ver todos (250)'));
        await tester.pumpAndSettle();
        expect(find.text('Higiene e Beleza'), findsOneWidget);
        expect(find.text('250 produtos'), findsOneWidget);
        expect(find.byType(GridView), findsOneWidget);
        expect(find.text('Produto Destaque 1'), findsOneWidget);
        expect(find.text('Produto Destaque 250'), findsNothing);

        // A grade é virtualizada, mas permite alcançar também o último item.
        await tester.drag(find.byType(GridView), const Offset(0, -100000));
        await tester.pumpAndSettle();
        expect(find.text('Produto Destaque 250'), findsOneWidget);

        // Voltar mantém a seção de origem disponível.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Ver todos (250)'), findsOneWidget);
      },
      () => _mockPharmacyClient(
        categories: [
          {
            'name': 'Higiene e Beleza',
            'items': [
              for (var i = 1; i <= 250; i++)
                {
                  'name': 'Produto Destaque $i',
                  'description': 'Unidade 1un',
                  'price': 'R\$ 10,00',
                  'priceOriginal': null,
                  'imageUrl': null,
                },
            ],
          },
        ],
      ),
    );
  });

  testWidgets('category product grid fits long product names and details', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ver todos (13)'));
        await tester.pumpAndSettle();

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
                'priceOriginal': null,
                'imageUrl': null,
              },
              for (var i = 2; i <= 13; i++)
                {
                  'name': 'Produto Destaque $i',
                  'description': 'Unidade 1un',
                  'price': 'R\$ 10,00',
                  'priceOriginal': null,
                  'imageUrl': null,
                },
            ],
          },
        ],
      ),
    );
  });

  testWidgets('shows an empty state when the pharmacy has no catalog', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: PharmacyPlacePage(
            prediction: prediction,
            tokenProvider: _testToken,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNothing);
      expect(find.text('Produtos ainda não disponíveis'), findsOneWidget);
      expect(
        find.text(
          'Esta farmácia ainda não cadastrou produtos para consulta pelo app.',
        ),
        findsOneWidget,
      );
      expect(find.text('Nenhum produto encontrado.'), findsNothing);
      expect(find.text('Adicionar'), findsNothing);
      expect(find.text('Cuidados com a Pele'), findsNothing);
      expect(find.byType(PlaceDetailScaffold), findsOneWidget);
    }, () => _mockPharmacyClient(categories: const []));
  });
}
