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
  'place_id': 'mapbox:real-id', 'description': address,
  'structured_formatting': {'main_text': 'Avenida Bernardo Sayão, 245', 'secondary_text': 'Centro, Imperatriz, MA'},
  'types': ['street_address'], 'distance_meters': 0,
  'meta': {'lat': -5.53, 'lng': -47.47},
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('resultado do Smille Foods mostra a foto real do perfil', (tester) async {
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

    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: AddressAutocompleteField(label: 'Destino', tokenProvider: () => 'test-token'),
      )));
      await tester.enterText(find.byType(TextField), 'Smille Foods');
      await tester.pump(const Duration(milliseconds: 801));
      await tester.pumpAndSettle();

      final image = tester.widget<Image>(find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is NetworkImage,
      ));
      expect((image.image as NetworkImage).url,
          '${ApiConfig.edgeApiBaseUrl}/geo/places/menu/photo/smille_foods_profile.png');
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((request) async {
      if (request.url.path.endsWith('/autocomplete')) {
        return http.Response(jsonEncode({
          'provider': 'catalog',
          'predictions': [prediction],
        }), 200);
      }
      return http.Response('{}', 200);
    }));
  });

  testWidgets('busca a próxima página de estabelecimentos ao rolar', (tester) async {
    final autocompleteRequests = <http.Request>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: SingleChildScrollView(
          child: AddressAutocompleteField(
            label: 'Destino',
            tokenProvider: () => 'test-token',
          ),
        ),
      )));
      await tester.enterText(find.byType(TextField), 'restaurantes');
      await tester.pump(const Duration(milliseconds: 801));
      await tester.pumpAndSettle();

      expect(find.text('Lugar 0'), findsOneWidget);
      expect(find.text('Lugar 10'), findsNothing);
      await tester.drag(find.byType(ListView).first, const Offset(0, -1200));
      await tester.pumpAndSettle();

      expect(autocompleteRequests, hasLength(2));
      expect(autocompleteRequests.last.url.queryParameters['placeOffset'], '10');
      expect(find.text('Lugar 10'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((request) async {
      if (!request.url.path.endsWith('/autocomplete')) {
        return http.Response('{}', 200);
      }
      autocompleteRequests.add(request);
      final offset = int.parse(request.url.queryParameters['placeOffset']!);
      final start = offset == 0 ? 0 : 10;
      return http.Response(
        jsonEncode({
          'predictions': List.generate(10, (index) {
            final placeNumber = start + index;
            return {
              'place_id': 'catalog:place:$placeNumber',
              'description': 'Lugar $placeNumber, Imperatriz',
              'structured_formatting': {
                'main_text': 'Lugar $placeNumber',
                'secondary_text': 'Imperatriz',
              },
              'types': ['restaurant'],
              'meta': {
                'kind': 'place',
                'lat': -5.53,
                'lng': -47.47,
              },
            };
          }),
          'pagination': {
            'placeOffset': offset,
            'hasMorePlaces': offset == 0,
          },
        }),
        200,
      );
    }));
  });

testWidgets('Search Box seleciona com sessão sem cache nem aprendizado', (tester) async {
  SharedPreferences.setMockInitialValues({});
  final requests = <http.Request>[];
  PlaceLocation? selected;
  String? session;
  await http.runWithClient(() async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: AddressAutocompleteField(label: 'Destino', tokenProvider: () => 'test',
        onPlaceSelected: (place) => selected = place),
    ))));
    await tester.enterText(find.byType(TextField), 'Rua Teste');
    await tester.pump(const Duration(milliseconds: 801));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rua Teste, Imperatriz'));
    await tester.pumpAndSettle();
    expect(selected?.lat, -5.53);
    expect(selected?.lng, -47.47);
    final details = requests.singleWhere((r) => r.url.path.endsWith('/details'));
    expect(details.url.queryParameters['sessionToken'], session);
    expect(requests.any((r) => r.url.path.contains('/learning/')), isFalse);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  }, () => MockClient((request) async {
    requests.add(request);
    if (request.url.path.endsWith('/autocomplete')) {
      session = request.url.queryParameters['sessionToken'];
      expect(session, isNotEmpty);
      return http.Response(jsonEncode({'predictions': [{
        'place_id': 'test-id', 'description': 'Rua Teste, Imperatriz',
        'meta': {'sessionToken': session},
      }]}), 200);
    }
    return http.Response(jsonEncode({'lat': -5.53, 'lng': -47.47,
      'address': 'Rua Teste, Imperatriz'}), 200);
  }));
});


  test('cache Mapbox preserva nome, endereço e coordenadas', () async {
    final cache = SearchCacheService();
    await cache.saveSearch('av bernado sayao 245', [PlacePrediction.fromJson(fixture)]);
    final result = (await cache.getCachedResults('av bernado sayao 245'))!.single;
    expect(result.mainText, 'Avenida Bernardo Sayão, 245');
    expect(result.secondaryText, 'Centro, Imperatriz, MA');
    expect(result.location!.lat, -5.53);
    expect(result.location!.lng, -47.47);
    expect(result.location!.formattedAddress, address);
  });

  test('coordenadas inválidas não podem ser selecionadas localmente', () {
    for (final meta in [{'lat': 91, 'lng': 0}, {'lat': 'abc', 'lng': 0}, {'lat': 0, 'lng': 181}]) {
      expect(PlacePrediction.fromJson({...fixture, 'meta': meta}).location, isNull);
    }
  });

  testWidgets('seleciona endereço Mapbox sem consultar detalhes nem refazer busca', (tester) async {
    final paths = <String>[];
    PlaceLocation? selected;
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: AddressAutocompleteField(label: 'Destino', tokenProvider: () => 'test-token',
          onPlaceSelected: (place) => selected = place),
      ))));
      await tester.enterText(find.byType(TextField), 'av bernado sayao 245');
      await tester.pump(const Duration(milliseconds: 801));
      await tester.pumpAndSettle();
      expect(find.text('Avenida Bernardo Sayão, 245'), findsOneWidget);
      final searches = paths.where((p) => p.endsWith('/autocomplete')).length;
      await tester.tap(find.text('Avenida Bernardo Sayão, 245'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(selected?.lat, -5.53);
      expect(selected?.lng, -47.47);
      expect(selected?.formattedAddress, address);
      expect(paths.any((p) => p.endsWith('/details')), isFalse);
      expect(paths.where((p) => p.endsWith('/autocomplete')).length, searches);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((request) async {
      paths.add(request.url.path);
      final Object data;
      if (request.url.path.endsWith('/autocomplete')) {
        data = {'predictions': [fixture]};
      } else if (request.url.path.endsWith('/analyze')) {
        data = {'originalQuery': 'av bernado sayao 245', 'correctedQuery': 'av bernado sayao 245'};
      } else {
        data = {};
      }
      return http.Response(jsonEncode(data), 200, headers: {'content-type': 'application/json'});
    }));
  });
}
