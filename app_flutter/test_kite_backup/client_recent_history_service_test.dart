import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/client_recent_history_service.dart';
import 'package:flowai/services/maps_service.dart';

void main() {
  test(
    'loads the user recent searches and stores from Cloudflare API',
    () async {
      final service = ClientRecentHistoryService(
        tokenProvider: () => 'client-token',
      );
      await http.runWithClient(
        () async {
          final history = await service.load();

          expect(history.searches.single.query, 'farmácia');
          expect(history.searches.single.selectedName, 'Drogaria Central');
          final store = history.stores.single;
          expect(store.name, 'Drogaria Central');
          expect(store.group, PlaceGroup.pharmacy);
          expect(store.toPrediction().location?.lat, -5.53);
        },
        () => MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, endsWith('/search/history'));
          expect(request.headers['Authorization'], 'Bearer client-token');
          return http.Response(
            jsonEncode({
              'recentSearches': [
                {'query': 'farmácia', 'selectedName': 'Drogaria Central'},
              ],
              'recentStores': [
                {
                  'placeId': 'catalog:place:pharmacy-1',
                  'name': 'Drogaria Central',
                  'address': 'Centro, Imperatriz',
                  'group': 'pharmacy',
                  'types': ['pharmacy'],
                  'lat': -5.53,
                  'lng': -47.47,
                  'storeSlug': null,
                },
              ],
            }),
            200,
          );
        }),
      );
    },
  );

  test(
    'records the query and opened place with the authenticated user',
    () async {
      final service = ClientRecentHistoryService(
        tokenProvider: () => 'client-token',
      );
      final place = PlacePrediction(
        placeId: 'catalog:place:pharmacy-1',
        description: 'Drogaria Central, Imperatriz',
        mainText: 'Drogaria Central',
        types: const ['pharmacy'],
        kind: PlacePredictionKind.place,
        group: PlaceGroup.pharmacy,
        meta: const {
          'lat': -5.53,
          'lng': -47.47,
          'storeSlug': 'drogaria-central',
        },
      );

      await http.runWithClient(
        () => service.recordSelection(query: 'farmácia', place: place),
        () => MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, endsWith('/search/history/selection'));
          expect(request.headers['Authorization'], 'Bearer client-token');
          expect(jsonDecode(request.body), {
            'query': 'farmácia',
            'placeId': 'catalog:place:pharmacy-1',
            'name': 'Drogaria Central',
            'address': 'Drogaria Central, Imperatriz',
            'group': 'pharmacy',
            'types': ['pharmacy'],
            'lat': -5.53,
            'lng': -47.47,
            'storeSlug': 'drogaria-central',
          });
          return http.Response('{"saved":true}', 200);
        }),
      );
    },
  );
}
