import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flowai/services/store_service.dart';

void main() {
  test(
    'searches professions and services for the client autocomplete',
    () async {
      final requests = <http.Request>[];
      final service = StoreService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/client/service-professions')) {
            return http.Response(
              jsonEncode({
                'professions': [
                  {'code': '715210', 'title': 'Pedreiro'},
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'services': [
                {
                  'id': 'service-1',
                  'title': 'Instalação elétrica',
                  'professionCode': '715210',
                  'professionTitle': 'Pedreiro',
                },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      final professions = await service.searchServiceProfessions(
        'pedreiro',
        provider: false,
      );
      final services = await service.searchServiceOfferings('instalação');

      expect(professions.single['code'], '715210');
      expect(services.single['professionCode'], '715210');
      expect(requests[0].url.queryParameters['q'], 'pedreiro');
      expect(requests[1].url.queryParameters['q'], 'instalação');
    },
  );

  test('discovers professionals using the selected profession code', () async {
    Uri? requested;
    final service = StoreService(
      client: MockClient((request) async {
        requested = request.url;
        return http.Response(
          jsonEncode({
            'professionals': [
              {
                'id': 'provider-1',
                'name': 'Ana Profissional',
                'professionCode': '715210',
                'professionName': 'Pedreiro',
                'distanceKm': 2.1,
              },
            ],
            'hasMore': false,
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);

    final professionals = await service.discoverNearbyProfessionals(
      latitude: -5.52,
      longitude: -47.47,
      professionCode: '715210',
      city: 'Imperatriz',
    );

    expect(professionals.single['name'], 'Ana Profissional');
    expect(requested?.queryParameters['professionCode'], '715210');
    expect(requested?.queryParameters['city'], 'Imperatriz');
  });
}
