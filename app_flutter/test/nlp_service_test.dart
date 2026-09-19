import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:velodireto/services/nlp_service.dart';

http.Response _json(Object body, {int status = 200}) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  group('NlpService', () {
    test('searchAiPlaces envia Bearer token e mapeia endereços reais',
        () async {
      String? authHeader;
      Uri? uri;

      final service = NlpService(
        tokenProvider: () => 'token-123',
        client: MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, endsWith('/ai/search'));
          authHeader = request.headers['Authorization'];
          uri = request.url;
          return _json({
            'originalQuery': 'hanburge',
            'correctedQuery': 'hamburguer',
            'intent': 'busca_comida',
            'category': 'food',
            'suggestions': ['hamburgueria', 'lanchonete'],
            'confidence': 0.9,
            'radius': 30000,
            'addresses': [
              {
                'name': 'Hamburgueria do Ze',
                'address': 'Av. Getulio Vargas, 100 - Centro',
                'lat': -5.53,
                'lng': -47.47,
                'category': 'Lanchonete',
              },
              {
                'name': 'Burger House',
                'address': 'Rua Brasil, 20',
                'lat': -5.6,
                'lng': -47.5,
                'category': 'Fast Food',
              },
            ],
          });
        }),
      );

      final results = await service.searchAiPlaces(
        'hanburge',
        originLat: -5.5266,
        originLng: -47.4777,
      );

      expect(authHeader, 'Bearer token-123');
      expect(uri!.queryParameters['q'], 'hanburge');
      expect(uri!.queryParameters['lat'], '-5.5266');
      expect(uri!.queryParameters['lng'], '-47.4777');
      expect(uri!.queryParameters['radius'], '30000');

      expect(results, hasLength(2));
      final first = results.first;
      expect(first.mainText, 'Hamburgueria do Ze');
      expect(first.secondaryText, 'Av. Getulio Vargas, 100 - Centro');
      expect(first.types, ['Lanchonete']);
      expect(first.placeId, startsWith('ai:'));
      // Distância haversine até a origem (~0,4 km) — valor plausível.
      expect(first.distanceMeters, greaterThan(100));
      expect(first.distanceMeters, lessThan(3000));
      expect(first.meta?['lat'], -5.53);
      // Ordenado por distância: primeiro mais perto que o segundo.
      expect(
        results.first.distanceMeters! <= results.last.distanceMeters!,
        isTrue,
      );
    });

    test('searchAiPlaces retorna vazio em 401 (sem inventar lugares)',
        () async {
      final service = NlpService(
        tokenProvider: () => 'token-invalido',
        client: MockClient((request) async =>
            _json({'error': 'Token invalido ou expirado'}, status: 401)),
      );

      final results = await service.searchAiPlaces('restaurante');
      expect(results, isEmpty);
    });

    test('analyzeQuery usa o token e o fallback local em 401', () async {
      final service = NlpService(
        tokenProvider: () => 'token-123',
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer token-123');
          expect(request.url.path, endsWith('/ai/analyze'));
          return _json({'error': 'Token invalido ou expirado'}, status: 401);
        }),
      );

      final analysis = await service.analyzeQuery('sorvete perto');
      // Fallback local reconhece a intenção de sorveteria.
      expect(analysis.intent, 'busca_sorveteria');
      expect(analysis.addresses, isEmpty);
    });
  });
}
