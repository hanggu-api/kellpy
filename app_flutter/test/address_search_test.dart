import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/constants/api_config.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/services/search_cache_service.dart';
import 'package:flowai/widgets/address_autocomplete_field.dart';

const address = 'Avenida Bernardo Sayão, 245, Centro, Imperatriz';
final fixture = <String, dynamic>{
  'place_id': 'mapbox:real-id',
  'description': address,
  'structured_formatting': {
    'main_text': 'Avenida Bernardo Sayão, 245',
    'secondary_text': 'Centro, Imperatriz, MA',
  },
  'types': ['street_address'],
  'distance_meters': 0,
  'meta': {'lat': -5.53, 'lng': -47.47},
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'exibe erro de sessão, permite tentar novamente e adicionar local no mapa',
    (tester) async {
      var autocompleteRequests = 0;
      var mapPickerOpened = false;

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: AddressAutocompleteField(
                  label: 'Destino',
                  tokenProvider: () => 'test-token',
                  onLocateOnMap: () => mapPickerOpened = true,
                ),
              ),
            ),
          );
          await tester.enterText(find.byType(TextField), 'Rua das Flores');
          await tester.pump(const Duration(milliseconds: 801));
          await tester.pumpAndSettle();

          expect(
            find.text(
              'Sua sessão expirou. Entre novamente para buscar endereços.',
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('address-autocomplete-retry')),
            findsOneWidget,
          );
          expect(find.text('Adicionar local no mapa'), findsOneWidget);
          await tester.tap(find.text('Adicionar local no mapa'));
          expect(mapPickerOpened, isTrue);

          await tester.tap(find.byKey(const Key('address-autocomplete-retry')));
          await tester.pump(const Duration(milliseconds: 801));
          await tester.pumpAndSettle();

          expect(autocompleteRequests, 2);
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/autocomplete')) {
            autocompleteRequests++;
            return http.Response('{}', 401);
          }
          return http.Response('{}', 200);
        }),
      );
    },
  );

  testWidgets('solicita sugestões de endereço no formulário de corrida', (
    tester,
  ) async {
    http.Request? autocompleteRequest;

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AddressAutocompleteField(
                label: 'Destino',
                addressOnly: true,
                tokenProvider: () => 'test-token',
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'Rua das Flores');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();

        expect(autocompleteRequest, isNotNull);
        expect(autocompleteRequest!.url.queryParameters['kind'], 'address');
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/autocomplete')) {
          autocompleteRequest = request;
        }
        return http.Response(jsonEncode({'predictions': []}), 200);
      }),
    );
  });

  testWidgets(
    'permite adicionar local no mapa junto aos resultados de locais',
    (tester) async {
      var mapPickerOpened = false;
      final placePrediction = {
        'place_id': 'catalog:place:store-1',
        'description': 'Mercado Central, Imperatriz',
        'structured_formatting': {
          'main_text': 'Mercado Central',
          'secondary_text': 'Imperatriz, MA',
        },
        'types': ['store'],
        'meta': {'kind': 'place', 'lat': -5.53, 'lng': -47.47},
      };

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: AddressAutocompleteField(
                  label: 'Destino',
                  tokenProvider: () => 'test-token',
                  onLocateOnMap: () => mapPickerOpened = true,
                ),
              ),
            ),
          );
          await tester.enterText(find.byType(TextField), 'Mercado Central');
          await tester.pump(const Duration(milliseconds: 801));
          await tester.pumpAndSettle();

          expect(find.text('Mercado Central'), findsNWidgets(2));
          expect(find.text('Adicionar local no mapa'), findsOneWidget);
          await tester.tap(find.text('Adicionar local no mapa'));
          expect(mapPickerOpened, isTrue);
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/autocomplete')) {
            return http.Response(
              jsonEncode({
                'provider': 'google',
                'predictions': [placePrediction],
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );
    },
  );

  testWidgets('resultado do Smille Foods mostra a foto real do perfil', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const prediction = {
      'place_id': 'catalog:place:3bbfe186-65f1-4a6a-bd2a-a0498825171a',
      'description': 'Restaurante Smille Foods, Imperatriz',
      'structured_formatting': {
        'main_text': 'Restaurante Smille Foods',
        'secondary_text': 'Imperatriz, MA',
      },
      'types': ['restaurant'],
      'meta': {'kind': 'place', 'lat': -5.53, 'lng': -47.47},
    };

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AddressAutocompleteField(
                label: 'Destino',
                tokenProvider: () => 'test-token',
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'Smille Foods');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();

        final image = tester.widget<Image>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                widget.image is ResizeImage &&
                (widget.image as ResizeImage).imageProvider is NetworkImage,
          ),
        );
        expect(
          ((image.image as ResizeImage).imageProvider as NetworkImage).url,
          '${ApiConfig.edgeApiBaseUrl}/geo/places/menu/photo/smille_foods_profile.png',
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/autocomplete')) {
          return http.Response(
            jsonEncode({
              'provider': 'catalog',
              'predictions': [prediction],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets('resultados de farmácia aparecem sem chip e cabeçalho de IA', (
    tester,
  ) async {
    const prediction = {
      'place_id': 'catalog:place:pharmacy-1',
      'description': 'Drogaria Central, Imperatriz',
      'structured_formatting': {
        'main_text': 'Drogaria Central',
        'secondary_text': 'Imperatriz, MA',
      },
      'types': ['pharmacy'],
      'meta': {'kind': 'place', 'lat': -5.53, 'lng': -47.47},
    };

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AddressAutocompleteField(
                label: 'Destino',
                tokenProvider: () => 'test-token',
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'farmácia');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();

        expect(find.text('Drogaria Central'), findsOneWidget);
        expect(find.text('Ver farmácia'), findsOneWidget);
        expect(find.text('IA: farmácia'), findsNothing);
        expect(find.text('FARMÁCIAS'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/autocomplete')) {
          return http.Response(
            jsonEncode({
              'provider': 'catalog',
              'nlp': {
                'kind': 'place',
                'category': 'pharmacy',
                'correctedQuery': 'farmácia',
              },
              'predictions': [prediction],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets('mostra endereço, foto e entrega para qualquer loja cadastrada', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AddressAutocompleteField(
                label: 'Destino',
                tokenProvider: () => 'test-token',
                searchBackendStores: true,
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'oficina');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();

        expect(find.text('Oficina Central'), findsOneWidget);
        expect(find.text('Rua das Flores, 10 - Centro'), findsOneWidget);
        expect(find.text('Faz entrega'), findsOneWidget);
        expect(find.text('Hotel Central'), findsOneWidget);
        expect(find.text('Sem entrega'), findsOneWidget);

        final image = tester.widget<Image>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                widget.image is ResizeImage &&
                (widget.image as ResizeImage).imageProvider is NetworkImage,
          ),
        );
        expect(
          ((image.image as ResizeImage).imageProvider as NetworkImage).url,
          'https://uber-backend.carrobomebarato.workers.dev/uploads/oficina.png',
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/stores/search')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'workshop-1',
                'slug': 'oficina-central',
                'name': 'Oficina Central',
                'type': 'generic',
                'deliveryEnabled': true,
                'heroImage': '/uploads/oficina.png',
                'location': {
                  'lat': -5.52,
                  'lng': -47.48,
                  'address': 'Rua das Flores, 10',
                  'neighborhood': 'Centro',
                  'city': 'Imperatriz',
                  'state': 'MA',
                },
              },
              {
                'id': 'hotel-1',
                'slug': 'hotel-central',
                'name': 'Hotel Central',
                'type': 'hotel',
                'deliveryEnabled': false,
                'location': {
                  'lat': -5.53,
                  'lng': -47.47,
                  'address': 'Avenida Principal, 50',
                  'city': 'Imperatriz',
                  'state': 'MA',
                },
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/autocomplete')) {
          return http.Response(
            jsonEncode({'provider': 'catalog', 'predictions': []}),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets(
    'resume endereço e mostra Ver detalhes ao lado para local genérico',
    (tester) async {
      const prediction = {
        'place_id': 'catalog:place:clinic-1',
        'description':
            'VittaJob - Clinica de Medicina e Segurança do Trabalho, Rua Sousa Lima, 54 - Centro, Imperatriz - MA, 65900-320, Brazil',
        'structured_formatting': {
          'main_text': 'VittaJob - Clinica de Medicina e Segurança do Trabalho',
          'secondary_text':
              'Rua Sousa Lima, 54 - Centro, Imperatriz - MA, 65900-320, Brazil',
        },
        'types': ['doctor'],
        'meta': {
          'kind': 'place',
          'category': 'Clínica médica',
          'lat': -5.5258108,
          'lng': -47.4867343,
          'storeImageUrl': 'https://images.example.test/vittajob.jpg',
        },
      };

      await http.runWithClient(
        () async {
          PlaceLocation? selectedDestination;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: AddressAutocompleteField(
                  label: 'Destino',
                  tokenProvider: () => 'test-token',
                  onPlaceSelected: (location) => selectedDestination = location,
                ),
              ),
            ),
          );
          await tester.enterText(find.byType(TextField), 'VittaJob');
          await tester.pump(const Duration(milliseconds: 801));
          await tester.pumpAndSettle();

          expect(
            find.text('Rua Sousa Lima, 54 - Centro, 65900-320'),
            findsOneWidget,
          );
          expect(find.textContaining('Imperatriz'), findsNothing);
          expect(find.textContaining('Brazil'), findsNothing);
          expect(
            find.byKey(const Key('address-autocomplete-place-details')),
            findsOneWidget,
          );
          expect(find.text('Ver detalhes'), findsOneWidget);
          expect(find.text('Pedir carro'), findsOneWidget);
          expect(find.byType(FilledButton), findsNothing);

          final image = tester.widget<Image>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Image &&
                  widget.image is ResizeImage &&
                  (widget.image as ResizeImage).imageProvider is NetworkImage,
            ),
          );
          expect(
            ((image.image as ResizeImage).imageProvider as NetworkImage).url,
            'https://images.example.test/vittajob.jpg',
          );

          await tester.tap(
            find.byKey(const Key('address-autocomplete-go-there')),
          );
          await tester.pumpAndSettle();
          expect(selectedDestination?.lat, -5.5258108);
          expect(selectedDestination?.lng, -47.4867343);
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/autocomplete')) {
            return http.Response(
              jsonEncode({
                'provider': 'catalog',
                'predictions': [prediction],
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );
    },
  );

  testWidgets('limpa o texto e os resultados do autocomplete', (tester) async {
    const prediction = {
      'place_id': 'catalog:place:pharmacy-1',
      'description': 'Drogaria Central, Imperatriz',
      'structured_formatting': {
        'main_text': 'Drogaria Central',
        'secondary_text': 'Imperatriz, MA',
      },
      'types': ['pharmacy'],
      'meta': {'kind': 'place', 'lat': -5.53, 'lng': -47.47},
    };

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AddressAutocompleteField(
                label: 'Destino',
                tokenProvider: () => 'test-token',
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'farmácia');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();

        expect(find.text('Drogaria Central'), findsOneWidget);
        expect(
          find.byKey(const Key('address-autocomplete-clear')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('address-autocomplete-clear')));
        await tester.pumpAndSettle();

        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
        expect(find.text('Drogaria Central'), findsNothing);
        expect(
          find.byKey(const Key('address-autocomplete-clear')),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/autocomplete')) {
          return http.Response(
            jsonEncode({
              'provider': 'catalog',
              'nlp': {'kind': 'place', 'category': 'pharmacy'},
              'predictions': [prediction],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets('mostra buscas e lojas recentes depois de limpar o campo', (
    tester,
  ) async {
    const prediction = {
      'place_id': 'catalog:place:pharmacy-1',
      'description': 'Drogaria Central, Imperatriz',
      'structured_formatting': {
        'main_text': 'Drogaria Central',
        'secondary_text': 'Imperatriz, MA',
      },
      'types': ['pharmacy'],
      'meta': {
        'kind': 'place',
        'group': 'pharmacy',
        'lat': -5.53,
        'lng': -47.47,
      },
    };

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DecoratedBox(
                decoration: const BoxDecoration(color: Colors.white),
                child: AddressAutocompleteField(
                  label: 'Destino',
                  tokenProvider: () => 'test-token',
                  showRecentHistory: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'farmácia');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();
        expect(find.text('Drogaria Central'), findsOneWidget);

        await tester.tap(find.byKey(const Key('address-autocomplete-clear')));
        await tester.pumpAndSettle();

        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
        expect(find.text('BUSCAS RECENTES'), findsOneWidget);
        expect(find.text('farmácia'), findsOneWidget);
        expect(find.text('LOJAS ACESSADAS'), findsOneWidget);
        expect(find.text('Mercado Central'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/search/history')) {
          return http.Response(
            jsonEncode({
              'recentSearches': [
                {'query': 'farmácia', 'selectedName': 'Drogaria Central'},
              ],
              'recentStores': [
                {
                  'placeId': 'catalog:place:market-1',
                  'name': 'Mercado Central',
                  'address': 'Centro, Imperatriz',
                  'group': 'generic',
                  'types': ['store'],
                  'lat': -5.53,
                  'lng': -47.47,
                  'storeSlug': null,
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/autocomplete')) {
          return http.Response(
            jsonEncode({
              'provider': 'catalog',
              'nlp': {'kind': 'place', 'category': 'pharmacy'},
              'predictions': [prediction],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets(
    'preenche o espaço livre e carrega mais 20 estabelecimentos ao rolar',
    (tester) async {
      final autocompleteRequests = <http.Request>[];
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Column(
                  children: [
                    Expanded(
                      child: AddressAutocompleteField(
                        label: 'Destino',
                        tokenProvider: () => 'test-token',
                        expandPlaceResults: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.enterText(find.byType(TextField), 'restaurantes');
          await tester.pump(const Duration(milliseconds: 801));
          await tester.pumpAndSettle();

          expect(find.text('Lugar 0'), findsOneWidget);
          expect(find.text('Lugar 20'), findsNothing);
          expect(
            tester.getSize(find.byType(ListView).first).height,
            greaterThan(300),
          );
          await tester.scrollUntilVisible(
            find.text('Lugar 19'),
            400,
            scrollable: find
                .descendant(
                  of: find.byType(ListView).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();

          expect(autocompleteRequests, hasLength(2));
          expect(
            autocompleteRequests.last.url.queryParameters['placeOffset'],
            '20',
          );
          expect(find.text('Lugar 20'), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (!request.url.path.endsWith('/autocomplete')) {
            return http.Response('{}', 200);
          }
          autocompleteRequests.add(request);
          final offset = int.parse(request.url.queryParameters['placeOffset']!);
          final start = offset;
          return http.Response(
            jsonEncode({
              'predictions': List.generate(20, (index) {
                final placeNumber = start + index;
                return {
                  'place_id': 'catalog:place:$placeNumber',
                  'description': 'Lugar $placeNumber, Imperatriz',
                  'structured_formatting': {
                    'main_text': 'Lugar $placeNumber',
                    'secondary_text': 'Imperatriz',
                  },
                  'types': ['restaurant'],
                  'meta': {'kind': 'place', 'lat': -5.53, 'lng': -47.47},
                };
              }),
              'pagination': {
                'placeOffset': offset,
                'placeLimit': 20,
                'hasMorePlaces': offset == 0,
              },
            }),
            200,
          );
        }),
      );
    },
  );

  testWidgets('Search Box seleciona com sessão sem cache nem aprendizado', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    PlaceLocation? selected;
    String? session;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AddressAutocompleteField(
                  label: 'Destino',
                  tokenProvider: () => 'test',
                  onPlaceSelected: (place) => selected = place,
                ),
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'Rua Teste');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rua Teste, Imperatriz'));
        await tester.pumpAndSettle();
        expect(selected?.lat, -5.53);
        expect(selected?.lng, -47.47);
        final details = requests.singleWhere(
          (r) => r.url.path.endsWith('/details'),
        );
        expect(details.url.queryParameters['sessionToken'], session);
        expect(requests.any((r) => r.url.path.contains('/learning/')), isFalse);
        expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/autocomplete')) {
          session = request.url.queryParameters['sessionToken'];
          expect(session, isNotEmpty);
          return http.Response(
            jsonEncode({
              'predictions': [
                {
                  'place_id': 'test-id',
                  'description': 'Rua Teste, Imperatriz',
                  'meta': {'sessionToken': session},
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'lat': -5.53,
            'lng': -47.47,
            'address': 'Rua Teste, Imperatriz',
          }),
          200,
        );
      }),
    );
  });

  test('cache Mapbox preserva nome, endereço e coordenadas', () async {
    final cache = SearchCacheService();
    await cache.saveSearch('av bernado sayao 245', [
      PlacePrediction.fromJson(fixture),
    ]);
    final result = (await cache.getCachedResults(
      'av bernado sayao 245',
    ))!.single;
    expect(result.mainText, 'Avenida Bernardo Sayão, 245');
    expect(result.secondaryText, 'Centro, Imperatriz, MA');
    expect(result.location!.lat, -5.53);
    expect(result.location!.lng, -47.47);
    expect(result.location!.formattedAddress, address);
  });

  test('coordenadas inválidas não podem ser selecionadas localmente', () {
    for (final meta in [
      {'lat': 91, 'lng': 0},
      {'lat': 'abc', 'lng': 0},
      {'lat': 0, 'lng': 181},
    ]) {
      expect(
        PlacePrediction.fromJson({...fixture, 'meta': meta}).location,
        isNull,
      );
    }
  });

  testWidgets(
    'seleciona endereço Mapbox sem consultar detalhes nem refazer busca',
    (tester) async {
      final paths = <String>[];
      PlaceLocation? selected;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: AddressAutocompleteField(
                    label: 'Destino',
                    tokenProvider: () => 'test-token',
                    onPlaceSelected: (place) => selected = place,
                  ),
                ),
              ),
            ),
          );
          await tester.enterText(
            find.byType(TextField),
            'av bernado sayao 245',
          );
          await tester.pump(const Duration(milliseconds: 801));
          await tester.pumpAndSettle();
          expect(find.text('Avenida Bernardo Sayão, 245'), findsOneWidget);
          final searches = paths
              .where((p) => p.endsWith('/autocomplete'))
              .length;
          await tester.tap(find.text('Avenida Bernardo Sayão, 245'));
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();
          expect(selected?.lat, -5.53);
          expect(selected?.lng, -47.47);
          expect(selected?.formattedAddress, address);
          expect(paths.any((p) => p.endsWith('/details')), isFalse);
          expect(
            paths.where((p) => p.endsWith('/autocomplete')).length,
            searches,
          );
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          paths.add(request.url.path);
          final Object data;
          if (request.url.path.endsWith('/autocomplete')) {
            data = {
              'predictions': [fixture],
            };
          } else if (request.url.path.endsWith('/analyze')) {
            data = {
              'originalQuery': 'av bernado sayao 245',
              'correctedQuery': 'av bernado sayao 245',
            };
          } else {
            data = {};
          }
          return http.Response(
            jsonEncode(data),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
    },
  );
}
