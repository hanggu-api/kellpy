import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/widgets/place_detail_scaffold.dart';
import 'package:flowai/widgets/pharmacy_place_page.dart';

String? _testToken() => 'test-token';
void _noop(double lat, double lng) {}

MockClient _mockPharmacyClient({
  String? phone = '5599999999999',
  List<String> openingHours = const ['terça-feira: Atendimento 24 horas'],
  List<Map<String, Object?>> categories = const [],
}) =>
    MockClient((request) async {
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
                0, (acc, c) => acc + ((c['items'] as List).length)),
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

  testWidgets(
    'renders the pharmacy catalog grouped by category with WhatsApp action',
    (tester) async {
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

          expect(find.text('Produtos da farmácia'), findsOneWidget);
          expect(
            find.text(
                'Consulte remedios e produtos direto com a farmacia no WhatsApp.'),
            findsOneWidget,
          );

          // Categorias na ordem do cardapio: chip de atalho + titulo da
          // secao (2 textos iguais por categoria).
          expect(find.text('Cuidados com a Pele'), findsNWidgets(2));
          expect(find.text('Higiene e Beleza'), findsNWidgets(2));
          expect(find.text('Parafina para Corpo Corpo Dourado 250g'),
              findsOneWidget);
          expect(find.text('Unidade 250g'), findsOneWidget);
          expect(find.text('R\$ 33,00'), findsOneWidget);
          expect(find.text('Escova Dental Kess Pro 10k 1un'), findsOneWidget);

          // Cada produto vira um card com consulta no WhatsApp (rotulo
          // curto "Consultar" no card estreito do carrossel).
          expect(find.text('Consultar'), findsNWidgets(3));
          // Placeholder da foto: capa + cards sem imagem (a imagem da rede
          // tambem cai no placeholder porque o teste bloqueia HTTP).
          expect(find.byIcon(Icons.medication_rounded), findsNWidgets(4));

          // Horarios vem do perfil (24h) — abaixo dos cards, precisa rolar.
          expect(find.byType(CustomScrollView), findsOneWidget);
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -4000),
          );
          await tester.pumpAndSettle();
          expect(find.text('Horarios'), findsOneWidget);
          expect(find.text('terça-feira: Atendimento 24 horas'), findsOneWidget);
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
    },
  );

  testWidgets(
    '"Ver todos" abre a grade completa da categoria (2 por linha)',
    (tester) async {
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

          // 13 itens: carrossel mostra os destaques e o botao "Ver todos".
          // (a lista horizontal e preguicosa: so os cards no viewport
          // do teste existem na arvore.)
          expect(find.text('Ver todos (13)'), findsOneWidget);
          expect(find.text('Produto Destaque 1'), findsOneWidget);
          expect(find.text('Produto Destaque 13'), findsNothing);
          expect(find.text('Consultar'), findsWidgets);

          // A secao fica abaixo da capa/perfil: rola ate os destaques.
          await tester.drag(
              find.byType(CustomScrollView), const Offset(0, -400));
          await tester.pumpAndSettle();

          // Abrir a grade: todos os itens com o rotulo completo.
          await tester.tap(find.text('Ver todos (13)'));
          await tester.pumpAndSettle();
          expect(find.text('Ver menos'), findsOneWidget);
          expect(find.text('Produto Destaque 13'), findsOneWidget);
          expect(find.text('Consultar disponibilidade'), findsNWidgets(13));

          // Fechar volta ao carrossel.
          await tester.tap(find.text('Ver menos'));
          await tester.pumpAndSettle();
          expect(find.text('Ver todos (13)'), findsOneWidget);
          expect(find.text('Produto Destaque 13'), findsNothing);
        },
        () => _mockPharmacyClient(
          categories: [
            {
              'name': 'Higiene e Beleza',
              'items': [
                for (var i = 1; i <= 13; i++)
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
    },
  );

  testWidgets(
    'keeps only the WhatsApp hint when the pharmacy has no catalog',
    (tester) async {
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            const MaterialApp(
              home: PharmacyPlacePage(
                prediction: prediction,
                tokenProvider: _testToken,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Produtos da farmácia'), findsOneWidget);
          expect(
            find.text(
                'Consulte remedios e produtos direto com a farmacia no WhatsApp.'),
            findsOneWidget,
          );
          expect(find.text('Consultar'), findsNothing);
          expect(find.text('Cuidados com a Pele'), findsNothing);
          expect(find.byType(PlaceDetailScaffold), findsOneWidget);
        },
        () => _mockPharmacyClient(categories: const []),
      );
    },
  );
}
