import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/constants/api_config.dart';
import 'package:flowai/screens/client/client_food_social_feed_screen.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/services/search_cache_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/theme/brand_theme.dart';
import 'package:flowai/widgets/address_autocomplete_field.dart';

String? _networkImageUrl(ImageProvider<Object> provider) {
  if (provider is CachedNetworkImageProvider) return provider.url;
  if (provider is NetworkImage) return provider.url;
  if (provider is ResizeImage) {
    return _networkImageUrl(provider.imageProvider);
  }
  return null;
}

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

  testWidgets('exibe mais de cinco sugestões de endereço e POI', (
    tester,
  ) async {
    final predictions = List.generate(
      6,
      (index) => {
        'place_id': 'mapbox:beira-rio-$index',
        'description': 'Beira Rio $index, Imperatriz',
        'structured_formatting': {
          'main_text': 'Beira Rio $index',
          'secondary_text': 'Imperatriz, MA',
        },
        'types': ['poi'],
        'meta': {
          'kind': 'address',
          'sessionToken': '11111111-1111-4111-8111-111111111111',
        },
      },
    );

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
        await tester.enterText(find.byType(TextField), 'beira rio');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();

        for (var index = 0; index < predictions.length; index++) {
          expect(find.text('Beira Rio $index'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/autocomplete')) {
          return http.Response(
            jsonEncode({'provider': 'mapbox', 'predictions': predictions}),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets('aplica filtros e layout de destino aos resultados', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    PlaceLocation? selectedDestination;

    final predictions = [
      {
        'place_id': 'place:restaurant',
        'description': 'Rua do Sol, 20, Imperatriz',
        'structured_formatting': {
          'main_text': 'Restaurante da Sonia',
          'secondary_text': 'Rua do Sol, 20, Imperatriz',
        },
        'types': ['restaurant'],
        'distance_meters': 5100,
        'meta': {
          'kind': 'place',
          'group': 'food',
          'openNow': true,
          'rating': 4.8,
          'lat': -5.53,
          'lng': -47.47,
        },
      },
      {
        'place_id': 'place:market',
        'description': 'Avenida Beira Rio, 100, Imperatriz',
        'structured_formatting': {
          'main_text': 'Mercado Beira Rio',
          'secondary_text': 'Avenida Beira Rio, 100, Imperatriz',
        },
        'types': ['supermarket'],
        'distance_meters': 2500,
        'meta': {
          'kind': 'place',
          'group': 'generic',
          'openNow': false,
          'rating': 4.5,
          'lat': -5.53,
          'lng': -47.47,
        },
      },
      {
        'place_id': 'mapbox:beira-rio',
        'description': 'Beira Rio, Imperatriz, Maranhão',
        'structured_formatting': {
          'main_text': 'Beira Rio',
          'secondary_text': 'Imperatriz, Maranhão, Brasil',
        },
        'types': ['poi'],
        'meta': {'kind': 'address', 'lat': -5.53, 'lng': -47.47},
      },
    ];

    await http.runWithClient(
      () async {
        var showSearch = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => showSearch
                    ? AddressAutocompleteField(
                        label: '',
                        destinationSearchLayout: true,
                        expandPlaceResults: true,
                        tokenProvider: () => 'test-token',
                        onPlaceSelected: (place) {
                          selectedDestination = place;
                          setState(() => showSearch = false);
                        },
                      )
                    : const Text('Destino selecionado'),
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'beira rio');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();

        expect(find.text('Filtros Rápidos'), findsOneWidget);
        expect(
          find.text('Locais e Estabelecimentos na região'),
          findsOneWidget,
        );
        expect(find.text('DESTINOS SUGERIDOS'), findsOneWidget);
        expect(find.text('Restaurante da Sonia'), findsOneWidget);
        expect(find.text('Mercado Beira Rio'), findsOneWidget);
        expect(
          find.byIcon(Icons.directions_car_filled_rounded),
          findsNWidgets(2),
        );
        expect(find.byIcon(Icons.two_wheeler_rounded), findsNWidgets(2));
        expect(find.text('Ver detalhes'), findsNothing);
        expect(tester.takeException(), isNull);

        final restaurantsFilter = find.widgetWithText(
          ChoiceChip,
          'Restaurantes',
        );
        await tester.ensureVisible(restaurantsFilter);
        await tester.tap(restaurantsFilter);
        await tester.pumpAndSettle();
        expect(find.text('Restaurante da Sonia'), findsOneWidget);
        expect(find.text('Mercado Beira Rio'), findsNothing);
        expect(find.text('Abertos agora'), findsNothing);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Todos'));
        await tester.pumpAndSettle();
        final marketsFilter = find.widgetWithText(ChoiceChip, 'Mercados');
        await tester.ensureVisible(marketsFilter);
        await tester.tap(marketsFilter);
        await tester.pumpAndSettle();
        expect(find.text('Mercado Beira Rio'), findsOneWidget);
        expect(find.text('Restaurante da Sonia'), findsNothing);

        await tester.ensureVisible(find.text('Beira Rio'));
        await tester.tap(find.text('Beira Rio'));
        await tester.pumpAndSettle();
        expect(selectedDestination?.lat, -5.53);
        expect(selectedDestination?.lng, -47.47);
        expect(find.text('Destino selecionado'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/autocomplete')) {
          return http.Response(jsonEncode({'predictions': predictions}), 200);
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets('seleciona sugestão expandida sem erro ao fechar a busca', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    PlaceLocation? selected;
    var showSearch = true;
    final prediction = {
      'place_id': 'mapbox:beira-rio',
      'description': 'Beira Rio, Imperatriz',
      'structured_formatting': {
        'main_text': 'Beira Rio',
        'secondary_text': 'Imperatriz, Maranhão',
      },
      'types': ['poi'],
      'meta': {'kind': 'address', 'lat': -5.53, 'lng': -47.47},
    };

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => showSearch
                    ? AddressAutocompleteField(
                        label: '',
                        destinationSearchLayout: true,
                        expandPlaceResults: true,
                        tokenProvider: () => 'test-token',
                        onPlaceSelected: (place) {
                          selected = place;
                          setState(() => showSearch = false);
                        },
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'Beira Rio');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();

        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pump();
        final result = find.descendant(
          of: find.byType(ListView).last,
          matching: find.text('Beira Rio'),
        );
        expect(result, findsOneWidget);
        await tester.tap(result);
        await tester.pumpAndSettle();

        expect(selected?.lat, -5.53);
        expect(selected?.lng, -47.47);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/autocomplete')) {
          return http.Response(
            jsonEncode({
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
    'mostra erro e permite tentar novamente quando detalhes da sugestão falham',
    (tester) async {
      var detailsRequests = 0;
      PlaceLocation? selected;
      final prediction = {
        'place_id': 'mapbox:street-without-coordinates',
        'description': 'Rua do Sol, Imperatriz',
        'structured_formatting': {
          'main_text': 'Rua do Sol',
          'secondary_text': 'Imperatriz, Maranhão',
        },
        'types': ['street_address'],
        'meta': {
          'kind': 'address',
          'sessionToken': '11111111-1111-4111-8111-111111111111',
        },
      };

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: AddressAutocompleteField(
                  label: 'Destino',
                  addressOnly: true,
                  tokenProvider: () => 'test-token',
                  onPlaceSelected: (place) => selected = place,
                ),
              ),
            ),
          );
          await tester.enterText(find.byType(TextField), 'Rua do Sol');
          await tester.pump(const Duration(milliseconds: 801));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Rua do Sol').last);
          await tester.pumpAndSettle();

          expect(detailsRequests, 1);
          expect(
            find.text(
              'Não foi possível localizar este endereço. Verifique a conexão e tente novamente.',
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('address-autocomplete-selection-retry')),
            findsOneWidget,
          );
          expect(selected, isNull);
          expect(tester.takeException(), isNull);

          await tester.tap(
            find.byKey(const Key('address-autocomplete-selection-retry')),
          );
          await tester.pumpAndSettle();

          expect(detailsRequests, 2);
          expect(selected?.lat, -5.53);
          expect(selected?.lng, -47.47);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/autocomplete')) {
            return http.Response(
              jsonEncode({
                'predictions': [prediction],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/details')) {
            detailsRequests++;
            if (detailsRequests == 1) {
              return http.Response('{}', 503);
            }
            return http.Response(
              jsonEncode({
                'lat': -5.53,
                'lng': -47.47,
                'address': 'Rua do Sol, Imperatriz',
              }),
              200,
            );
          }
          return http.Response('[]', 200);
        }),
      );
    },
  );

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

        final expectedImageUrl =
            '${ApiConfig.edgeApiBaseUrl}/geo/places/menu/photo/smille_foods_profile.png';
        final image = tester.widget<Image>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                _networkImageUrl(widget.image) == expectedImageUrl,
          ),
        );
        expect(_networkImageUrl(image.image), expectedImageUrl);
        expect(find.text('Saiba mais'), findsOneWidget);
        expect(find.text('Ver cardápio'), findsNothing);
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

        final expectedImageUrl =
            '${Uri.parse(ApiConfig.storeApiBaseUrl).origin}/uploads/oficina.png';
        final image = tester.widget<Image>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                _networkImageUrl(widget.image) == expectedImageUrl,
          ),
        );
        expect(_networkImageUrl(image.image), expectedImageUrl);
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
    'mostra até dois locais cadastrados antes dos resultados TomTom',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const predictions = [
        {
          'place_id': 'catalog:place:market-one',
          'description': 'Mercado do Bairro Um, Imperatriz',
          'structured_formatting': {
            'main_text': 'Mercado do Bairro Um',
            'secondary_text': 'Imperatriz, MA',
          },
          'types': ['store'],
          'meta': {'kind': 'place', 'lat': -5.53, 'lng': -47.47},
        },
        {
          'place_id': 'catalog:place:market-two',
          'description': 'Mercado do Bairro Dois, Imperatriz',
          'structured_formatting': {
            'main_text': 'Mercado do Bairro Dois',
            'secondary_text': 'Imperatriz, MA',
          },
          'types': ['store'],
          'meta': {'kind': 'place', 'lat': -5.53, 'lng': -47.47},
        },
        {
          'place_id': 'catalog:place:market-three',
          'description': 'Mercado do Bairro Três, Imperatriz',
          'structured_formatting': {
            'main_text': 'Mercado do Bairro Três',
            'secondary_text': 'Imperatriz, MA',
          },
          'types': ['store'],
          'meta': {'kind': 'place', 'lat': -5.53, 'lng': -47.47},
        },
        {
          'place_id': 'tomtom:market-central',
          'description': 'Mercado Central, Imperatriz',
          'structured_formatting': {
            'main_text': 'Mercado Central',
            'secondary_text': 'Imperatriz, MA',
          },
          'types': ['point_of_interest'],
          'meta': {'kind': 'place', 'lat': -5.53, 'lng': -47.47},
        },
      ];

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: AddressAutocompleteField(
                  label: 'Destino',
                  tokenProvider: () => 'test-token',
                  searchBackendStores: true,
                  destinationSearchLayout: true,
                ),
              ),
            ),
          );
          await tester.enterText(find.byType(TextField), 'Mercado');
          await tester.pump(const Duration(milliseconds: 801));
          await tester.pumpAndSettle();

          final firstLocal = find.text('Mercado do Bairro Um');
          final secondLocal = find.text('Mercado do Bairro Dois');
          final tomtom = find.text('Mercado Central');
          expect(firstLocal, findsOneWidget);
          expect(secondLocal, findsOneWidget);
          expect(find.text('Mercado do Bairro Três'), findsNothing);
          expect(tomtom, findsOneWidget);
          expect(
            tester.getTopLeft(firstLocal).dy,
            lessThan(tester.getTopLeft(secondLocal).dy),
          );
          expect(
            tester.getTopLeft(secondLocal).dy,
            lessThan(tester.getTopLeft(tomtom).dy),
          );
          expect(find.textContaining('Rua Um'), findsOneWidget);
          expect(find.text('5,2 km'), findsOneWidget);
          expect(find.text('~12 min'), findsOneWidget);
          expect(
            find.byIcon(Icons.directions_car_filled_rounded),
            findsNWidgets(3),
          );
          expect(find.byIcon(Icons.two_wheeler_rounded), findsNWidgets(3));
          expect(
            tester
                .widget<Icon>(
                  find.byIcon(Icons.directions_car_filled_rounded).first,
                )
                .color,
            BrandColors.primary,
          );
          expect(
            tester
                .widget<Icon>(
                  find.byIcon(Icons.directions_car_filled_rounded).first,
                )
                .size,
            AppAppearance.layoutSize20,
          );
          expect(
            tester
                .widget<Icon>(find.byIcon(Icons.two_wheeler_rounded).first)
                .color,
            BrandColors.positive,
          );
          expect(
            tester
                .widget<Icon>(find.byIcon(Icons.two_wheeler_rounded).first)
                .size,
            AppAppearance.layoutSize20,
          );
          final fareLabel = tester.widget<Text>(
            find
                .byWidgetPredicate(
                  (widget) =>
                      widget is Text && widget.data?.contains('R\$') == true,
                )
                .first,
          );
          expect(fareLabel.style?.fontSize, AppAppearance.fontSizeBodyLarge);
          expect(fareLabel.style?.color, BrandColors.ink);
          final distanceLabel = tester.widget<Text>(find.text('5,2 km'));
          expect(distanceLabel.style?.fontSize, AppAppearance.fontSizeSmall);
          final logo = tester.widget<Image>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Image &&
                  _networkImageUrl(widget.image) ==
                      'https://images.example.test/market-one-logo.png',
            ),
          );
          expect(
            _networkImageUrl(logo.image),
            'https://images.example.test/market-one-logo.png',
          );
          expect(find.text('Pedir carro'), findsNothing);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/stores/search')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'market-one',
                  'slug': 'mercado-bairro-um',
                  'name': 'Mercado do Bairro Um',
                  'type': 'generic',
                  'distanceKm': 5.2,
                  'logoImage':
                      'https://images.example.test/market-one-logo.png',
                  'heroImage':
                      'https://images.example.test/market-one-hero.png',
                  'location': {
                    'lat': -5.53,
                    'lng': -47.47,
                    'address': 'Rua Um, 10',
                    'city': 'Imperatriz',
                    'state': 'MA',
                  },
                },
                {
                  'id': 'market-two',
                  'slug': 'mercado-bairro-dois',
                  'name': 'Mercado do Bairro Dois',
                  'type': 'generic',
                  'location': {
                    'lat': -5.53,
                    'lng': -47.47,
                    'address': 'Rua Dois, 20',
                    'city': 'Imperatriz',
                    'state': 'MA',
                  },
                },
                {
                  'id': 'market-three',
                  'slug': 'mercado-bairro-tres',
                  'name': 'Mercado do Bairro Três',
                  'type': 'generic',
                  'location': {
                    'lat': -5.53,
                    'lng': -47.47,
                    'address': 'Rua Três, 30',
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
              jsonEncode({
                'provider': 'catalog+tomtom',
                'predictions': predictions,
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
    },
  );

  testWidgets('Saiba mais abre o feed social da loja de comida', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const prediction = {
      'place_id': 'catalog:place:smille-place-id',
      'description': 'Restaurante Smille Foods, Imperatriz',
      'structured_formatting': {
        'main_text': 'Restaurante Smille Foods',
        'secondary_text': 'Imperatriz, MA',
      },
      'types': ['restaurant'],
      'meta': {'kind': 'place', 'lat': -5.53, 'lng': -47.47, 'group': 'food'},
    };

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
        await tester.enterText(find.byType(TextField), 'Smille Foods');
        await tester.pump(const Duration(milliseconds: 801));
        await tester.pumpAndSettle();

        expect(find.text('Saiba mais'), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('address-autocomplete-place-details')),
        );
        await tester.pumpAndSettle();

        final feed = tester.widget<ClientFoodSocialFeedScreen>(
          find.byType(ClientFoodSocialFeedScreen),
        );
        expect(feed.restaurantPlaceId, 'smille-store-id');
        expect(feed.restaurantName, 'Restaurante Smille Foods');
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/stores/search')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'smille-store-id',
                'slug': 'smille-foods',
                'name': 'Restaurante Smille Foods',
                'type': 'food',
                'location': {
                  'lat': -5.53,
                  'lng': -47.47,
                  'address': 'Rodovia Pedro Neiva de Santana',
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
            jsonEncode({
              'provider': 'catalog',
              'predictions': [prediction],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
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

          const expectedImageUrl = 'https://images.example.test/vittajob.jpg';
          final image = tester.widget<Image>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Image &&
                  _networkImageUrl(widget.image) == expectedImageUrl,
            ),
          );
          expect(_networkImageUrl(image.image), expectedImageUrl);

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
          await tester.scrollUntilVisible(
            find.text('Lugar 20'),
            400,
            scrollable: find
                .descendant(
                  of: find.byType(ListView).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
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
              'provider': 'tomtom',
              'predictions': List.generate(20, (index) {
                final placeNumber = start + index;
                return {
                  'place_id': 'tomtom:place:$placeNumber',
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
