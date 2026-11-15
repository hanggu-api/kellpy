import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/widgets/place_page.dart';

void main() {
  testWidgets(
    'shows the loading indicator while profile requests are pending',
    (tester) async {
      final profileResponse = Completer<http.Response>();
      final menuResponse = Completer<http.Response>();

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            const MaterialApp(
              home: PlacePage(
                prediction: PlacePrediction(
                  placeId: 'test-place',
                  description: 'Endereço de teste',
                  mainText: 'Local de teste',
                ),
                tokenProvider: _testToken,
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));

          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          final transition = tester.widget<SliverFadeTransition>(
            find.byType(SliverFadeTransition),
          );
          expect(transition.opacity.value, greaterThan(0));

          profileResponse.complete(http.Response('{}', 200));
          menuResponse.complete(http.Response('{}', 200));
          await tester.pumpAndSettle();
        },
        () => MockClient((request) {
          if (request.url.path.endsWith('/profile')) {
            return profileResponse.future;
          }
          if (request.url.path.endsWith('/menu')) return menuResponse.future;
          return Future.value(http.Response('{}', 404));
        }),
      );
    },
  );

  testWidgets(
    'catalog page keeps post header below category carousel semantics',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semantics = tester.ensureSemantics();
      const weekdays = [
        'segunda-feira',
        'terça-feira',
        'quarta-feira',
        'quinta-feira',
        'sexta-feira',
        'sábado',
        'domingo',
      ];
      final today = weekdays[DateTime.now().weekday - 1];

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            const MaterialApp(
              home: PlacePage(
                prediction: PlacePrediction(
                  placeId: 'catalog:place:test-place',
                  description: 'Av. Pedro Neiva de Santana, Imperatriz',
                  mainText: 'Restaurante Smille Foods',
                  kind: PlacePredictionKind.place,
                  meta: {'lat': -5.53, 'lng': -47.47},
                ),
                tokenProvider: _testToken,
                onRideHere: _noop,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final openStatus = find.textContaining('Aberta - Fecha 23:59');
          expect(openStatus, findsOneWidget);
          final statusContainer = find
              .ancestor(of: openStatus, matching: find.byType(Container))
              .first;
          expect(
            (tester.widget<Container>(statusContainer).decoration!
                    as BoxDecoration)
                .color,
            Colors.transparent,
          );

          final carousel = find.byKey(
            const ValueKey('place-category-carousel'),
          );
          final postHeader = find.text('Restaurante Smille Foods').last;
          expect(
            tester.getTopLeft(postHeader).dy,
            greaterThanOrEqualTo(tester.getBottomLeft(carousel).dy),
          );
          semantics.dispose();
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/profile')) {
            return http.Response(
              jsonEncode({
                'name': 'Restaurante Smille Foods',
                'address': 'Av. Pedro Neiva de Santana, Imperatriz',
                'category': 'restaurant',
                'openingHours': ['$today: 00:00 - 23:59'],
                'openNow': true,
                'source': 'catalog',
                'social': {'whatsapp': '5599999999999'},
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/menu')) {
            return http.Response(
              jsonEncode({
                'itemCount': 1,
                'categories': [
                  {
                    'name': 'Lanches',
                    'items': [
                      {
                        'name': 'Hambúrguer artesanal',
                        'price': 'R\$ 25,00',
                        'imageUrl': 'https://example.com/burger.png',
                      },
                    ],
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
    },
  );

  testWidgets('falls back to the phone when the WhatsApp field is blank', (
    tester,
  ) async {
    const launcherChannel = MethodChannel('plugins.flutter.io/url_launcher');
    final launchedUrls = <Uri>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(launcherChannel, (call) async {
          if (call.method == 'launch') {
            final arguments = call.arguments as Map<Object?, Object?>;
            launchedUrls.add(Uri.parse(arguments['url']! as String));
            return true;
          }
          return false;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(launcherChannel, null),
    );

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: PlacePage(
              prediction: PlacePrediction(
                placeId: 'test-place',
                description: 'Endereço de teste',
                mainText: 'Local de teste',
              ),
              tokenProvider: _testToken,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -1200),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pedir'));
        await tester.pumpAndSettle();

        expect(launchedUrls, hasLength(1));
        expect(launchedUrls.single.host, 'wa.me');
        expect(launchedUrls.single.path, '/5599999999999');
        expect(
          launchedUrls.single.queryParameters['text'],
          'Olá! Tenho interesse no item: Item de teste (R\$ 10,00).',
        );
      },
      () => _mockPlaceClient(
        phone: '+55 (99) 99999-9999',
        social: const {'whatsapp': ''},
        categories: const [
          {
            'name': 'Comida',
            'items': [
              {'name': 'Item de teste', 'price': 'R\$ 10,00'},
            ],
          },
        ],
      ),
    );
  });

  testWidgets('does not show empty contact actions', (tester) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: PlacePage(
              prediction: PlacePrediction(
                placeId: 'test-place',
                description: 'Endereço de teste',
                mainText: 'Local de teste',
              ),
              tokenProvider: _testToken,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Contatos'), findsNothing);
      },
      () => _mockPlaceClient(
        social: const {
          'whatsapp': '',
          'instagram': ' ',
          'facebook': '',
          'orderUrl': ' ',
          'email': '',
        },
      ),
    );
  });

  testWidgets('uses Portuguese section labels and hides the all-items title', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: PlacePage(
              prediction: PlacePrediction(
                placeId: 'test-place',
                description: 'Endereço de teste',
                mainText: 'Local de teste',
              ),
              tokenProvider: _testToken,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('place-selected-category-title')),
          findsNothing,
        );
        await tester.tap(find.text('Comida').first);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('place-selected-category-title')),
          findsOneWidget,
        );
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -1400),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sobre'), findsOneWidget);
        expect(find.text('Horários de funcionamento'), findsOneWidget);
        expect(find.text('About'), findsNothing);
        expect(find.text('Opening hours'), findsNothing);
      },
      () => _mockPlaceClient(
        editorial: 'Descrição do local.',
        openingHours: const ['segunda-feira: 08:00 - 18:00'],
        categories: const [
          {
            'name': 'Comida',
            'items': [
              {'name': 'Item', 'price': 'R\$ 10,00'},
            ],
          },
        ],
      ),
    );
  });

  for (final scenario in [
    (category: 'restaurant', title: 'Cardápio', action: 'Pedir'),
    (
      category: 'pharmacy',
      title: 'Produtos da farmácia',
      action: 'Consultar disponibilidade',
    ),
    (category: 'gym', title: 'Aulas e serviços', action: 'Consultar horários'),
    (
      category: 'hotel',
      title: 'Hospedagem e serviços',
      action: 'Consultar disponibilidade',
    ),
    (
      category: 'gas_station',
      title: 'Combustíveis e serviços',
      action: 'Consultar preços',
    ),
    (
      category: 'medical_clinic',
      title: 'Especialidades e atendimentos',
      action: 'Agendar consulta',
    ),
  ]) {
    testWidgets(
      'uses the ${scenario.category} layout from the saved place category',
      (tester) async {
        await http.runWithClient(
          () async {
            await tester.pumpWidget(
              const MaterialApp(
                home: PlacePage(
                  prediction: PlacePrediction(
                    placeId: 'catalog:place:category-test',
                    description: 'Endereço de teste',
                    mainText: 'Local de teste',
                    kind: PlacePredictionKind.place,
                  ),
                  tokenProvider: _testToken,
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.text(scenario.title), findsOneWidget);
            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(0, -900),
            );
            await tester.pumpAndSettle();
            expect(find.text(scenario.action), findsOneWidget);
          },
          () => _mockPlaceClient(
            placeCategory: scenario.category,
            categories: const [
              {
                'name': 'Opções',
                'items': [
                  {'name': 'Item de teste', 'price': 'R\$ 10,00'},
                ],
              },
            ],
          ),
        );
      },
    );
  }

  testWidgets('shows feedback when the system cannot open a link', (
    tester,
  ) async {
    const launcherChannel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(launcherChannel, (call) async => false);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(launcherChannel, null),
    );

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: PlacePage(
              prediction: PlacePrediction(
                placeId: 'test-place',
                description: 'Endereço de teste',
                mainText: 'Local de teste',
              ),
              tokenProvider: _testToken,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('WhatsApp'));
        await tester.pumpAndSettle();

        expect(find.text('Não foi possível abrir este link.'), findsOneWidget);
      },
      () => _mockPlaceClient(
        phone: '5599999999999',
        social: const {'whatsapp': '5599999999999'},
      ),
    );
  });

  testWidgets('builds catalog cards lazily while scrolling', (tester) async {
    final items = List.generate(
      40,
      (index) => {'name': 'Produto ${index + 1}', 'price': 'R\$ 10,00'},
    );

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: PlacePage(
              prediction: PlacePrediction(
                placeId: 'test-place',
                description: 'Endereço de teste',
                mainText: 'Local de teste',
              ),
              tokenProvider: _testToken,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Produto 40'), findsNothing);
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -1200),
        );
        await tester.pumpAndSettle();
        expect(find.text('Produto 1'), findsOneWidget);
        expect(find.text('Produto 40'), findsNothing);
      },
      () => _mockPlaceClient(
        phone: '5599999999999',
        social: const {'whatsapp': '5599999999999'},
        categories: [
          {'name': 'Comida', 'items': items},
        ],
      ),
    );
  });

  testWidgets('keeps the top actions available while the cover scrolls away', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: PlacePage(
          prediction: PlacePrediction(
            placeId: 'test-place',
            description:
                'Restaurante de teste, Imperatriz, Maranhão, próximo ao centro da cidade e avenida principal',
            mainText:
                'Restaurante de teste em Imperatriz com um nome longo para permitir testar a rolagem completa da capa da página',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final appBar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
    expect(appBar.pinned, isTrue);
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byIcon(Icons.place_rounded), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byIcon(Icons.place_rounded), findsOneWidget);
  });
}

String? _testToken() => 'test-token';
void _noop() {}

MockClient _mockPlaceClient({
  String? phone,
  String? placeCategory,
  String? editorial,
  List<dynamic> openingHours = const [],
  Map<String, dynamic> social = const {},
  List<dynamic> categories = const [],
}) {
  return MockClient((request) async {
    if (request.url.path.endsWith('/profile')) {
      return http.Response(
        jsonEncode({
          'name': 'Local de teste',
          'address': 'Endereço de teste',
          ...?phone == null ? null : {'phone': phone},
          ...?placeCategory == null ? null : {'category': placeCategory},
          ...?editorial == null ? null : {'editorial': editorial},
          if (openingHours.isNotEmpty) 'openingHours': openingHours,
          'social': social,
          'source': 'catalog',
        }),
        200,
      );
    }
    if (request.url.path.endsWith('/menu')) {
      return http.Response(
        jsonEncode({'categories': categories, 'itemCount': categories.length}),
        200,
      );
    }
    return http.Response('{}', 404);
  });
}
